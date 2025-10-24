-- School Attendance and Grading Schema (MySQL 8+)
-- Safe to run multiple times due to IF NOT EXISTS and CREATE OR REPLACE where possible

-- Create database (optional). Comment out if you already have one selected
-- CREATE DATABASE IF NOT EXISTS school;
-- USE school;

-- Core reference tables
CREATE TABLE IF NOT EXISTS students (
  student_id INT AUTO_INCREMENT PRIMARY KEY,
  external_id VARCHAR(64) UNIQUE,
  first_name VARCHAR(100) NOT NULL,
  last_name VARCHAR(100) NOT NULL,
  email VARCHAR(255) UNIQUE,
  status ENUM('active','inactive','graduated','transferred') DEFAULT 'active',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS teachers (
  teacher_id INT AUTO_INCREMENT PRIMARY KEY,
  external_id VARCHAR(64) UNIQUE,
  first_name VARCHAR(100) NOT NULL,
  last_name VARCHAR(100) NOT NULL,
  email VARCHAR(255) UNIQUE,
  status ENUM('active','inactive') DEFAULT 'active',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS terms (
  term_id INT AUTO_INCREMENT PRIMARY KEY,
  name VARCHAR(100) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  CONSTRAINT chk_term_dates CHECK (start_date <= end_date)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS courses (
  course_id INT AUTO_INCREMENT PRIMARY KEY,
  code VARCHAR(32) UNIQUE NOT NULL,
  name VARCHAR(255) NOT NULL,
  credits DECIMAL(4,1) DEFAULT 0,
  is_active BOOLEAN DEFAULT TRUE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS sections (
  section_id INT AUTO_INCREMENT PRIMARY KEY,
  course_id INT NOT NULL,
  term_id INT NOT NULL,
  teacher_id INT NOT NULL,
  section_code VARCHAR(64) UNIQUE,
  schedule_json JSON NULL,
  capacity INT DEFAULT 9999,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_sections_course FOREIGN KEY (course_id) REFERENCES courses(course_id),
  CONSTRAINT fk_sections_term FOREIGN KEY (term_id) REFERENCES terms(term_id),
  CONSTRAINT fk_sections_teacher FOREIGN KEY (teacher_id) REFERENCES teachers(teacher_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS enrollments (
  enrollment_id INT AUTO_INCREMENT PRIMARY KEY,
  student_id INT NOT NULL,
  section_id INT NOT NULL,
  enrolled_on DATE NOT NULL DEFAULT (CURRENT_DATE),
  status ENUM('enrolled','dropped','completed') DEFAULT 'enrolled',
  UNIQUE KEY uniq_student_section (student_id, section_id),
  CONSTRAINT fk_enroll_student FOREIGN KEY (student_id) REFERENCES students(student_id),
  CONSTRAINT fk_enroll_section FOREIGN KEY (section_id) REFERENCES sections(section_id)
) ENGINE=InnoDB;

-- Class meetings and attendance
CREATE TABLE IF NOT EXISTS class_sessions (
  session_id INT AUTO_INCREMENT PRIMARY KEY,
  section_id INT NOT NULL,
  session_date DATE NOT NULL,
  starts_at TIME NULL,
  ends_at TIME NULL,
  topic VARCHAR(255) NULL,
  UNIQUE KEY uniq_section_date (section_id, session_date),
  CONSTRAINT fk_session_section FOREIGN KEY (section_id) REFERENCES sections(section_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS attendance (
  attendance_id INT AUTO_INCREMENT PRIMARY KEY,
  session_id INT NOT NULL,
  enrollment_id INT NOT NULL,
  status ENUM('present','absent','late','excused') NOT NULL,
  marked_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  marked_by INT NULL,
  UNIQUE KEY uniq_session_enrollment (session_id, enrollment_id),
  CONSTRAINT fk_attendance_session FOREIGN KEY (session_id) REFERENCES class_sessions(session_id),
  CONSTRAINT fk_attendance_enroll FOREIGN KEY (enrollment_id) REFERENCES enrollments(enrollment_id)
) ENGINE=InnoDB;

-- Assignments and grading
CREATE TABLE IF NOT EXISTS assignment_groups (
  group_id INT AUTO_INCREMENT PRIMARY KEY,
  section_id INT NOT NULL,
  name VARCHAR(100) NOT NULL,
  weight_percent DECIMAL(5,2) NOT NULL,
  CONSTRAINT chk_weight_range CHECK (weight_percent >= 0 AND weight_percent <= 100),
  CONSTRAINT fk_group_section FOREIGN KEY (section_id) REFERENCES sections(section_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS assignments (
  assignment_id INT AUTO_INCREMENT PRIMARY KEY,
  group_id INT NOT NULL,
  title VARCHAR(255) NOT NULL,
  max_points DECIMAL(8,2) NOT NULL,
  due_date DATE NULL,
  is_extra_credit BOOLEAN DEFAULT FALSE,
  CONSTRAINT fk_assignment_group FOREIGN KEY (group_id) REFERENCES assignment_groups(group_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS grade_entries (
  grade_id INT AUTO_INCREMENT PRIMARY KEY,
  assignment_id INT NOT NULL,
  enrollment_id INT NOT NULL,
  points_earned DECIMAL(8,2) NOT NULL,
  graded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  grader_id INT NULL,
  UNIQUE KEY uniq_assignment_enrollment (assignment_id, enrollment_id),
  CONSTRAINT fk_grade_assignment FOREIGN KEY (assignment_id) REFERENCES assignments(assignment_id),
  CONSTRAINT fk_grade_enrollment FOREIGN KEY (enrollment_id) REFERENCES enrollments(enrollment_id)
) ENGINE=InnoDB;

-- Rollups
CREATE TABLE IF NOT EXISTS attendance_summary (
  summary_id INT AUTO_INCREMENT PRIMARY KEY,
  enrollment_id INT NOT NULL UNIQUE,
  total_sessions INT NOT NULL DEFAULT 0,
  presents INT NOT NULL DEFAULT 0,
  absents INT NOT NULL DEFAULT 0,
  lates INT NOT NULL DEFAULT 0,
  excused INT NOT NULL DEFAULT 0,
  attendance_percent DECIMAL(6,3) NOT NULL DEFAULT 0.000,
  CONSTRAINT fk_att_sum_enroll FOREIGN KEY (enrollment_id) REFERENCES enrollments(enrollment_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS gradebook_summary (
  summary_id INT AUTO_INCREMENT PRIMARY KEY,
  enrollment_id INT NOT NULL UNIQUE,
  total_weight DECIMAL(7,3) NOT NULL DEFAULT 0.000,
  weighted_score DECIMAL(9,3) NOT NULL DEFAULT 0.000,
  overall_percent DECIMAL(7,3) NOT NULL DEFAULT 0.000,
  letter_grade CHAR(2) NULL,
  CONSTRAINT fk_grade_sum_enroll FOREIGN KEY (enrollment_id) REFERENCES enrollments(enrollment_id)
) ENGINE=InnoDB;

-- Grade scales
CREATE TABLE IF NOT EXISTS grade_scale (
  scale_id INT AUTO_INCREMENT PRIMARY KEY,
  section_id INT NOT NULL,
  min_percent DECIMAL(6,3) NOT NULL,
  max_percent DECIMAL(6,3) NOT NULL,
  letter CHAR(2) NOT NULL,
  CONSTRAINT chk_scale_range CHECK (min_percent <= max_percent),
  CONSTRAINT fk_scale_section FOREIGN KEY (section_id) REFERENCES sections(section_id)
) ENGINE=InnoDB;

-- Index helpers
CREATE INDEX IF NOT EXISTS idx_enrollments_student ON enrollments(student_id);
CREATE INDEX IF NOT EXISTS idx_enrollments_section ON enrollments(section_id);
CREATE INDEX IF NOT EXISTS idx_attendance_session ON attendance(session_id);
CREATE INDEX IF NOT EXISTS idx_grade_entries_enrollment ON grade_entries(enrollment_id);
CREATE INDEX IF NOT EXISTS idx_assignments_group ON assignments(group_id);
