-- MySQL 8+ Stored Procedures for School Attendance and Grading
-- Run after schema.sql

DELIMITER $$

-- 1) Create a term
DROP PROCEDURE IF EXISTS sp_create_term $$
CREATE PROCEDURE sp_create_term(IN p_name VARCHAR(100), IN p_start DATE, IN p_end DATE)
BEGIN
  INSERT INTO terms(name, start_date, end_date)
  VALUES (p_name, p_start, p_end);
END $$

-- 2) Create a course section
DROP PROCEDURE IF EXISTS sp_create_section $$
CREATE PROCEDURE sp_create_section(
  IN p_course_code VARCHAR(32),
  IN p_term_id INT,
  IN p_teacher_email VARCHAR(255),
  IN p_section_code VARCHAR(64)
)
BEGIN
  DECLARE v_course_id INT;
  DECLARE v_teacher_id INT;

  SELECT course_id INTO v_course_id FROM courses WHERE code = p_course_code;
  IF v_course_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Course not found';
  END IF;

  SELECT teacher_id INTO v_teacher_id FROM teachers WHERE email = p_teacher_email;
  IF v_teacher_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Teacher not found';
  END IF;

  INSERT INTO sections(course_id, term_id, teacher_id, section_code)
  VALUES (v_course_id, p_term_id, v_teacher_id, p_section_code);
END $$

-- 3) Enroll a student to a section
DROP PROCEDURE IF EXISTS sp_enroll_student $$
CREATE PROCEDURE sp_enroll_student(
  IN p_student_email VARCHAR(255),
  IN p_section_code VARCHAR(64)
)
BEGIN
  DECLARE v_student_id INT;
  DECLARE v_section_id INT;

  SELECT student_id INTO v_student_id FROM students WHERE email = p_student_email;
  IF v_student_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not found';
  END IF;

  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;
  IF v_section_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Section not found';
  END IF;

  INSERT INTO enrollments(student_id, section_id)
  VALUES (v_student_id, v_section_id)
  ON DUPLICATE KEY UPDATE status = 'enrolled', enrolled_on = CURRENT_DATE;
END $$

-- 4) Drop (unenroll) a student from a section
DROP PROCEDURE IF EXISTS sp_drop_student $$
CREATE PROCEDURE sp_drop_student(
  IN p_student_email VARCHAR(255),
  IN p_section_code VARCHAR(64)
)
BEGIN
  DECLARE v_student_id INT;
  DECLARE v_section_id INT;

  SELECT student_id INTO v_student_id FROM students WHERE email = p_student_email;
  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;

  UPDATE enrollments
  SET status = 'dropped'
  WHERE student_id = v_student_id AND section_id = v_section_id;
END $$

-- 5) Create assignment group
DROP PROCEDURE IF EXISTS sp_create_assignment_group $$
CREATE PROCEDURE sp_create_assignment_group(
  IN p_section_code VARCHAR(64),
  IN p_name VARCHAR(100),
  IN p_weight DECIMAL(5,2)
)
BEGIN
  DECLARE v_section_id INT;
  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;
  IF v_section_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Section not found';
  END IF;
  INSERT INTO assignment_groups(section_id, name, weight_percent)
  VALUES (v_section_id, p_name, p_weight);
END $$

-- 6) Create assignment
DROP PROCEDURE IF EXISTS sp_create_assignment $$
CREATE PROCEDURE sp_create_assignment(
  IN p_group_id INT,
  IN p_title VARCHAR(255),
  IN p_max_points DECIMAL(8,2),
  IN p_due_date DATE,
  IN p_extra BOOLEAN
)
BEGIN
  INSERT INTO assignments(group_id, title, max_points, due_date, is_extra_credit)
  VALUES (p_group_id, p_title, p_max_points, p_due_date, p_extra);
END $$

-- 7) Upsert grade entry
DROP PROCEDURE IF EXISTS sp_upsert_grade $$
CREATE PROCEDURE sp_upsert_grade(
  IN p_assignment_id INT,
  IN p_student_email VARCHAR(255),
  IN p_points DECIMAL(8,2)
)
BEGIN
  DECLARE v_enrollment_id INT;
  DECLARE v_student_id INT;
  DECLARE v_section_id INT;

  SELECT student_id INTO v_student_id FROM students WHERE email = p_student_email;
  IF v_student_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not found';
  END IF;

  SELECT sec.section_id INTO v_section_id
  FROM assignments a
  JOIN assignment_groups g ON g.group_id = a.group_id
  JOIN sections sec ON sec.section_id = g.section_id
  WHERE a.assignment_id = p_assignment_id;

  SELECT enrollment_id INTO v_enrollment_id
  FROM enrollments
  WHERE student_id = v_student_id AND section_id = v_section_id;

  IF v_enrollment_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student is not enrolled in this section';
  END IF;

  INSERT INTO grade_entries(assignment_id, enrollment_id, points_earned)
  VALUES (p_assignment_id, v_enrollment_id, p_points)
  ON DUPLICATE KEY UPDATE points_earned = VALUES(points_earned), graded_at = CURRENT_TIMESTAMP;
END $$

-- 8) Mark attendance for a session
DROP PROCEDURE IF EXISTS sp_mark_attendance $$
CREATE PROCEDURE sp_mark_attendance(
  IN p_section_code VARCHAR(64),
  IN p_session_date DATE,
  IN p_student_email VARCHAR(255),
  IN p_status ENUM('present','absent','late','excused')
)
BEGIN
  DECLARE v_section_id INT;
  DECLARE v_enrollment_id INT;
  DECLARE v_session_id INT;

  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;
  IF v_section_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Section not found';
  END IF;

  SELECT cs.session_id INTO v_session_id
  FROM class_sessions cs
  WHERE cs.section_id = v_section_id AND cs.session_date = p_session_date;

  IF v_session_id IS NULL THEN
    -- create session implicitly
    INSERT INTO class_sessions(section_id, session_date) VALUES (v_section_id, p_session_date);
    SET v_session_id = LAST_INSERT_ID();
  END IF;

  SELECT e.enrollment_id INTO v_enrollment_id
  FROM enrollments e
  JOIN students s ON s.student_id = e.student_id AND s.email = p_student_email
  WHERE e.section_id = v_section_id;

  IF v_enrollment_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not enrolled in section';
  END IF;

  INSERT INTO attendance(session_id, enrollment_id, status)
  VALUES (v_session_id, v_enrollment_id, p_status)
  ON DUPLICATE KEY UPDATE status = VALUES(status), marked_at = CURRENT_TIMESTAMP;
END $$

-- 9) Recalculate all grade summaries for a section
DROP PROCEDURE IF EXISTS sp_recalc_section_grades $$
CREATE PROCEDURE sp_recalc_section_grades(IN p_section_code VARCHAR(64))
BEGIN
  DECLARE v_section_id INT;
  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;
  IF v_section_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Section not found';
  END IF;

  UPDATE gradebook_summary s
  JOIN (
    SELECT e.enrollment_id,
           SUM(CASE WHEN gs.grp_percent IS NOT NULL THEN g.weight_percent ELSE 0 END) AS total_weight,
           SUM(CASE WHEN gs.grp_percent IS NOT NULL THEN g.weight_percent * gs.grp_percent ELSE 0 END) AS weighted_sum
    FROM enrollments e
    JOIN sections sec ON sec.section_id = e.section_id
    LEFT JOIN assignment_groups g ON g.section_id = sec.section_id
    LEFT JOIN (
      SELECT a.group_id, ge.enrollment_id,
             CASE 
               WHEN SUM(CASE WHEN a.is_extra_credit THEN 0 ELSE a.max_points END) > 0
                 THEN 100 * SUM(ge.points_earned) / SUM(CASE WHEN a.is_extra_credit THEN 0 ELSE a.max_points END)
               ELSE NULL
             END AS grp_percent
      FROM assignments a
      JOIN grade_entries ge ON ge.assignment_id = a.assignment_id
      GROUP BY a.group_id, ge.enrollment_id
    ) gs ON gs.group_id = g.group_id AND gs.enrollment_id = e.enrollment_id
    WHERE e.section_id = v_section_id
    GROUP BY e.enrollment_id
  ) calc ON calc.enrollment_id = s.enrollment_id
  SET s.total_weight = IFNULL(calc.total_weight, 0),
      s.weighted_score = IFNULL(calc.weighted_sum, 0),
      s.overall_percent = CASE WHEN IFNULL(calc.total_weight,0) > 0 THEN (calc.weighted_sum / calc.total_weight) ELSE 0 END;

  UPDATE gradebook_summary s2
  JOIN enrollments e2 ON e2.enrollment_id = s2.enrollment_id
  SET s2.letter_grade = (
    SELECT sc.letter
    FROM grade_scale sc
    WHERE sc.section_id = e2.section_id
      AND s2.overall_percent BETWEEN sc.min_percent AND sc.max_percent
    ORDER BY sc.min_percent DESC
    LIMIT 1
  )
  WHERE e2.section_id = v_section_id;
END $$

-- 10) Upsert grade scale band
DROP PROCEDURE IF EXISTS sp_upsert_grade_scale $$
CREATE PROCEDURE sp_upsert_grade_scale(
  IN p_section_code VARCHAR(64),
  IN p_min DECIMAL(6,3),
  IN p_max DECIMAL(6,3),
  IN p_letter CHAR(2)
)
BEGIN
  DECLARE v_section_id INT;
  SELECT section_id INTO v_section_id FROM sections WHERE section_code = p_section_code;
  IF v_section_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Section not found';
  END IF;

  -- Simple upsert by delete+insert to avoid overlap complexity
  DELETE FROM grade_scale WHERE section_id = v_section_id AND letter = p_letter;
  INSERT INTO grade_scale(section_id, min_percent, max_percent, letter)
  VALUES (v_section_id, p_min, p_max, p_letter);
END $$

DELIMITER ;
