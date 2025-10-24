-- MySQL 8+ Triggers for School Attendance and Grading
-- Note: Run after schema.sql

-- DELIMITER needed for multi-statement triggers
DELIMITER $$

-- 1) AFTER INSERT on class_sessions: seed default 'absent' attendance rows
DROP TRIGGER IF EXISTS trg_class_sessions_ai_seed_attendance $$
CREATE TRIGGER trg_class_sessions_ai_seed_attendance
AFTER INSERT ON class_sessions
FOR EACH ROW
BEGIN
  -- Seed attendance as 'absent' for all currently enrolled students in the section
  INSERT IGNORE INTO attendance (session_id, enrollment_id, status)
  SELECT NEW.session_id, e.enrollment_id, 'absent'
  FROM enrollments e
  WHERE e.section_id = NEW.section_id AND e.status = 'enrolled';

  -- Update attendance summaries for impacted enrollments
  UPDATE attendance_summary s
  JOIN (
    SELECT a.enrollment_id,
           COUNT(*) AS total_sessions,
           SUM(CASE WHEN a.status='present' THEN 1 ELSE 0 END) AS presents,
           SUM(CASE WHEN a.status='absent' THEN 1 ELSE 0 END) AS absents,
           SUM(CASE WHEN a.status='late' THEN 1 ELSE 0 END) AS lates,
           SUM(CASE WHEN a.status='excused' THEN 1 ELSE 0 END) AS excused
    FROM attendance a
    JOIN class_sessions cs ON cs.session_id = a.session_id
    WHERE cs.session_id = NEW.session_id
    GROUP BY a.enrollment_id
  ) agg ON agg.enrollment_id = s.enrollment_id
  SET s.total_sessions = COALESCE(agg.total_sessions, 0),
      s.presents = COALESCE(agg.presents, 0),
      s.absents = COALESCE(agg.absents, 0),
      s.lates = COALESCE(agg.lates, 0),
      s.excused = COALESCE(agg.excused, 0),
      s.attendance_percent = CASE 
        WHEN COALESCE(agg.total_sessions, 0) > 0 THEN 100 * ((COALESCE(agg.presents,0)) + 0.5 * COALESCE(agg.lates,0)) / COALESCE(agg.total_sessions,1)
        ELSE 0 END;
END $$

-- 2) AFTER INSERT on enrollments: create summaries and seed attendance for existing sessions
DROP TRIGGER IF EXISTS trg_enrollments_ai_seed_and_summaries $$
CREATE TRIGGER trg_enrollments_ai_seed_and_summaries
AFTER INSERT ON enrollments
FOR EACH ROW
BEGIN
  -- Ensure summary rows exist
  INSERT IGNORE INTO attendance_summary (enrollment_id) VALUES (NEW.enrollment_id);
  INSERT IGNORE INTO gradebook_summary (enrollment_id) VALUES (NEW.enrollment_id);

  -- Seed attendance for existing sessions in the section
  INSERT IGNORE INTO attendance (session_id, enrollment_id, status)
  SELECT cs.session_id, NEW.enrollment_id, 'absent'
  FROM class_sessions cs
  WHERE cs.section_id = NEW.section_id;

  -- Recompute attendance summary for this enrollment
  UPDATE attendance_summary s
  LEFT JOIN (
    SELECT a.enrollment_id,
           COUNT(*) AS total_sessions,
           SUM(CASE WHEN a.status='present' THEN 1 ELSE 0 END) AS presents,
           SUM(CASE WHEN a.status='absent' THEN 1 ELSE 0 END) AS absents,
           SUM(CASE WHEN a.status='late' THEN 1 ELSE 0 END) AS lates,
           SUM(CASE WHEN a.status='excused' THEN 1 ELSE 0 END) AS excused
    FROM attendance a
    WHERE a.enrollment_id = NEW.enrollment_id
    GROUP BY a.enrollment_id
  ) agg ON agg.enrollment_id = s.enrollment_id
  SET s.total_sessions = COALESCE(agg.total_sessions, 0),
      s.presents = COALESCE(agg.presents, 0),
      s.absents = COALESCE(agg.absents, 0),
      s.lates = COALESCE(agg.lates, 0),
      s.excused = COALESCE(agg.excused, 0),
      s.attendance_percent = CASE 
        WHEN COALESCE(agg.total_sessions, 0) > 0 THEN 100 * ((COALESCE(agg.presents,0)) + 0.5 * COALESCE(agg.lates,0)) / COALESCE(agg.total_sessions,1)
        ELSE 0 END
  WHERE s.enrollment_id = NEW.enrollment_id;
END $$

-- Helper block to recalc one enrollment's grade summary
-- Used inline inside triggers 6-10
-- The logic is duplicated in each trigger for simplicity (triggers cannot call procedures)

-- 3) AFTER INSERT on attendance: update attendance summary
DROP TRIGGER IF EXISTS trg_attendance_ai_update_summary $$
CREATE TRIGGER trg_attendance_ai_update_summary
AFTER INSERT ON attendance
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO attendance_summary (enrollment_id) VALUES (NEW.enrollment_id);

  UPDATE attendance_summary s
  LEFT JOIN (
    SELECT a.enrollment_id,
           COUNT(*) AS total_sessions,
           SUM(CASE WHEN a.status='present' THEN 1 ELSE 0 END) AS presents,
           SUM(CASE WHEN a.status='absent' THEN 1 ELSE 0 END) AS absents,
           SUM(CASE WHEN a.status='late' THEN 1 ELSE 0 END) AS lates,
           SUM(CASE WHEN a.status='excused' THEN 1 ELSE 0 END) AS excused
    FROM attendance a
    WHERE a.enrollment_id = NEW.enrollment_id
    GROUP BY a.enrollment_id
  ) agg ON agg.enrollment_id = s.enrollment_id
  SET s.total_sessions = COALESCE(agg.total_sessions, 0),
      s.presents = COALESCE(agg.presents, 0),
      s.absents = COALESCE(agg.absents, 0),
      s.lates = COALESCE(agg.lates, 0),
      s.excused = COALESCE(agg.excused, 0),
      s.attendance_percent = CASE 
        WHEN COALESCE(agg.total_sessions, 0) > 0 THEN 100 * ((COALESCE(agg.presents,0)) + 0.5 * COALESCE(agg.lates,0)) / COALESCE(agg.total_sessions,1)
        ELSE 0 END
  WHERE s.enrollment_id = NEW.enrollment_id;
END $$

-- 4) AFTER UPDATE on attendance: update attendance summary
DROP TRIGGER IF EXISTS trg_attendance_au_update_summary $$
CREATE TRIGGER trg_attendance_au_update_summary
AFTER UPDATE ON attendance
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO attendance_summary (enrollment_id) VALUES (NEW.enrollment_id);

  UPDATE attendance_summary s
  LEFT JOIN (
    SELECT a.enrollment_id,
           COUNT(*) AS total_sessions,
           SUM(CASE WHEN a.status='present' THEN 1 ELSE 0 END) AS presents,
           SUM(CASE WHEN a.status='absent' THEN 1 ELSE 0 END) AS absents,
           SUM(CASE WHEN a.status='late' THEN 1 ELSE 0 END) AS lates,
           SUM(CASE WHEN a.status='excused' THEN 1 ELSE 0 END) AS excused
    FROM attendance a
    WHERE a.enrollment_id = NEW.enrollment_id
    GROUP BY a.enrollment_id
  ) agg ON agg.enrollment_id = s.enrollment_id
  SET s.total_sessions = COALESCE(agg.total_sessions, 0),
      s.presents = COALESCE(agg.presents, 0),
      s.absents = COALESCE(agg.absents, 0),
      s.lates = COALESCE(agg.lates, 0),
      s.excused = COALESCE(agg.excused, 0),
      s.attendance_percent = CASE 
        WHEN COALESCE(agg.total_sessions, 0) > 0 THEN 100 * ((COALESCE(agg.presents,0)) + 0.5 * COALESCE(agg.lates,0)) / COALESCE(agg.total_sessions,1)
        ELSE 0 END
  WHERE s.enrollment_id = NEW.enrollment_id;
END $$

-- 5) AFTER DELETE on attendance: update attendance summary
DROP TRIGGER IF EXISTS trg_attendance_ad_update_summary $$
CREATE TRIGGER trg_attendance_ad_update_summary
AFTER DELETE ON attendance
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO attendance_summary (enrollment_id) VALUES (OLD.enrollment_id);

  UPDATE attendance_summary s
  LEFT JOIN (
    SELECT a.enrollment_id,
           COUNT(*) AS total_sessions,
           SUM(CASE WHEN a.status='present' THEN 1 ELSE 0 END) AS presents,
           SUM(CASE WHEN a.status='absent' THEN 1 ELSE 0 END) AS absents,
           SUM(CASE WHEN a.status='late' THEN 1 ELSE 0 END) AS lates,
           SUM(CASE WHEN a.status='excused' THEN 1 ELSE 0 END) AS excused
    FROM attendance a
    WHERE a.enrollment_id = OLD.enrollment_id
    GROUP BY a.enrollment_id
  ) agg ON agg.enrollment_id = s.enrollment_id
  SET s.total_sessions = COALESCE(agg.total_sessions, 0),
      s.presents = COALESCE(agg.presents, 0),
      s.absents = COALESCE(agg.absents, 0),
      s.lates = COALESCE(agg.lates, 0),
      s.excused = COALESCE(agg.excused, 0),
      s.attendance_percent = CASE 
        WHEN COALESCE(agg.total_sessions, 0) > 0 THEN 100 * ((COALESCE(agg.presents,0)) + 0.5 * COALESCE(agg.lates,0)) / COALESCE(agg.total_sessions,1)
        ELSE 0 END
  WHERE s.enrollment_id = OLD.enrollment_id;
END $$

-- Helper: Recalculate grade summary for a set of enrollments via UPDATE+JOIN
-- Used in triggers 6-10

-- 6) AFTER INSERT on grade_entries: recalc grade summary for that enrollment
DROP TRIGGER IF EXISTS trg_grade_entries_ai_recalc $$
CREATE TRIGGER trg_grade_entries_ai_recalc
AFTER INSERT ON grade_entries
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO gradebook_summary (enrollment_id) VALUES (NEW.enrollment_id);

  -- Compute weighted and total weight for this enrollment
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
    WHERE e.enrollment_id = NEW.enrollment_id
    GROUP BY e.enrollment_id
  ) calc ON calc.enrollment_id = s.enrollment_id
  SET s.total_weight = IFNULL(calc.total_weight, 0),
      s.weighted_score = IFNULL(calc.weighted_sum, 0),
      s.overall_percent = CASE WHEN IFNULL(calc.total_weight,0) > 0 THEN (calc.weighted_sum / calc.total_weight) ELSE 0 END;

  -- Update letter grade based on grade_scale and overall_percent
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
  WHERE s2.enrollment_id = NEW.enrollment_id;
END $$

-- 7) AFTER UPDATE on grade_entries: recalc grade summary for that enrollment
DROP TRIGGER IF EXISTS trg_grade_entries_au_recalc $$
CREATE TRIGGER trg_grade_entries_au_recalc
AFTER UPDATE ON grade_entries
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO gradebook_summary (enrollment_id) VALUES (NEW.enrollment_id);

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
    WHERE e.enrollment_id = NEW.enrollment_id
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
  WHERE s2.enrollment_id = NEW.enrollment_id;
END $$

-- 8) AFTER DELETE on grade_entries: recalc grade summary for that enrollment
DROP TRIGGER IF EXISTS trg_grade_entries_ad_recalc $$
CREATE TRIGGER trg_grade_entries_ad_recalc
AFTER DELETE ON grade_entries
FOR EACH ROW
BEGIN
  INSERT IGNORE INTO gradebook_summary (enrollment_id) VALUES (OLD.enrollment_id);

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
    WHERE e.enrollment_id = OLD.enrollment_id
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
  WHERE s2.enrollment_id = OLD.enrollment_id;
END $$

-- 9) AFTER UPDATE on assignments: recalc grades for section of the assignment
DROP TRIGGER IF EXISTS trg_assignments_au_recalc_section $$
CREATE TRIGGER trg_assignments_au_recalc_section
AFTER UPDATE ON assignments
FOR EACH ROW
BEGIN
  DECLARE v_section_id INT;
  SELECT g.section_id INTO v_section_id FROM assignment_groups g WHERE g.group_id = NEW.group_id;

  -- Update all enrollments in this section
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

-- 10) AFTER UPDATE on assignment_groups: recalc grades for that section
DROP TRIGGER IF EXISTS trg_assignment_groups_au_recalc_section $$
CREATE TRIGGER trg_assignment_groups_au_recalc_section
AFTER UPDATE ON assignment_groups
FOR EACH ROW
BEGIN
  -- Update all enrollments in this section due to weight change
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
    WHERE e.section_id = NEW.section_id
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
  WHERE e2.section_id = NEW.section_id;
END $$

DELIMITER ;
