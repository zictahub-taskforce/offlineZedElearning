-- Schema of the bundled offline database (assets/sqlite_db_files/sqlLiteElearning.db).
-- Mirrors the curriculum tables of the Laravel platform. Filled by tool/build_offline_db.py.

CREATE TABLE `users` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` TEXT NOT NULL,
  `email` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL
);

CREATE TABLE `grades` (
  `grade_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `grade_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL
);

CREATE TABLE `subjects` (
  `subject_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `subject_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL
);

CREATE TABLE `syllabi` (
  `syllabus_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `grade_id` INTEGER NOT NULL,
  `subject_id` INTEGER NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`grade_id`) REFERENCES `grades`(`grade_id`),
  FOREIGN KEY (`subject_id`) REFERENCES `subjects`(`subject_id`)
);

CREATE TABLE `topics` (
  `topic_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `syllabus_id` INTEGER NOT NULL,
  `topic_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `order` INTEGER DEFAULT NULL,
  FOREIGN KEY (`syllabus_id`) REFERENCES `syllabi`(`syllabus_id`)
);

CREATE TABLE `subtopics` (
  `subtopic_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `topic_id` INTEGER NOT NULL,
  `subtopic_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `order` INTEGER,
  FOREIGN KEY (`topic_id`) REFERENCES `topics`(`topic_id`)
);

CREATE TABLE `outcomes` (
  `outcome_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `subtopic_id` INTEGER NOT NULL,
  `outcome_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `order` INTEGER DEFAULT NULL,
  FOREIGN KEY (`subtopic_id`) REFERENCES `subtopics`(`subtopic_id`)
);

CREATE TABLE `lessons` (
  `lesson_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `outcome_id` INTEGER NOT NULL,
  `user_id` INTEGER NOT NULL,
  `lesson_name` TEXT DEFAULT NULL,
  `description` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `status` INTEGER NOT NULL DEFAULT 0,
  `deleted_at` DATETIME DEFAULT NULL,
  `lesson_order` INTEGER DEFAULT NULL,
  FOREIGN KEY (`outcome_id`) REFERENCES `outcomes`(`outcome_id`),
  FOREIGN KEY (`user_id`) REFERENCES `users`(`id`)
);

CREATE TABLE `lesson_phase_types` (
  `lesson_phase_type_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `lesson_phase_types_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL
);

CREATE TABLE `lesson_phases` (
  `lesson_phase_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `lesson_id` INTEGER NOT NULL,
  `lesson_phase_type_id` INTEGER NOT NULL,
  `tip` TEXT DEFAULT NULL,
  `description` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`lesson_id`) REFERENCES `lessons`(`lesson_id`)
);

CREATE TABLE `texts` (
  `text_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `user_id` INTEGER NOT NULL,
  `title` TEXT DEFAULT NULL,
  `text_content` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `practical_activity_tip` TEXT DEFAULT NULL,
  `selections` TEXT DEFAULT NULL,
  `images` TEXT DEFAULT NULL,
  `main_image` TEXT DEFAULT NULL,
  FOREIGN KEY (`user_id`) REFERENCES `users`(`id`)
);

CREATE TABLE `lesson_texts` (
  `lesson_text_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `lesson_phase_id` INTEGER NOT NULL,
  `text_id` INTEGER NOT NULL,
  `sort_order` INTEGER NOT NULL DEFAULT 0,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`lesson_phase_id`) REFERENCES `lesson_phases`(`lesson_phase_id`),
  FOREIGN KEY (`text_id`) REFERENCES `texts`(`text_id`)
);

CREATE TABLE `media` (
  `media_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `user_id` INTEGER NOT NULL,
  `media_name` TEXT DEFAULT NULL,
  `media_url` TEXT DEFAULT NULL,
  `media_url_480p` TEXT DEFAULT NULL,
  `media_type` TEXT DEFAULT NULL,
  `size` INTEGER DEFAULT NULL,
  `media_description` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `text_position` TEXT DEFAULT NULL,
  FOREIGN KEY (`user_id`) REFERENCES `users`(`id`)
);

CREATE TABLE `lesson_files` (
  `lesson_file_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `lesson_phase_id` INTEGER NOT NULL,
  `media_id` INTEGER NOT NULL,
  `sort_order` INTEGER NOT NULL DEFAULT 0,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`lesson_phase_id`) REFERENCES `lesson_phases`(`lesson_phase_id`),
  FOREIGN KEY (`media_id`) REFERENCES `media`(`media_id`)
);

CREATE TABLE `assessments` (
  `assessment_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `assessment_name` TEXT NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `user_id` INTEGER NOT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  `assessment_description` TEXT DEFAULT NULL,
  `assessment_order` INTEGER DEFAULT NULL,
  FOREIGN KEY (`user_id`) REFERENCES `users`(`id`)
);

CREATE TABLE `lesson_assessments` (
  `lesson_assessment_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `lesson_phase_id` INTEGER NOT NULL,
  `assessment_id` INTEGER NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`lesson_phase_id`) REFERENCES `lesson_phases`(`lesson_phase_id`),
  FOREIGN KEY (`assessment_id`) REFERENCES `assessments`(`assessment_id`)
);

CREATE TABLE `lesson_progress` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `user_id` INTEGER NOT NULL,
  `lesson_id` INTEGER NOT NULL,
  `lesson_phase_id` INTEGER NOT NULL,
  `progress` INTEGER NOT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`user_id`) REFERENCES `users`(`id`),
  FOREIGN KEY (`lesson_id`) REFERENCES `lessons`(`lesson_id`),
  FOREIGN KEY (`lesson_phase_id`) REFERENCES `lesson_phases`(`lesson_phase_id`)
);

CREATE TABLE `questions` (
  `question_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `assessment_id` INTEGER NOT NULL,
  `question_text` TEXT NOT NULL,
  `question_type` TEXT NOT NULL,
  `options` TEXT DEFAULT NULL,
  `correct_answer` TEXT DEFAULT NULL,
  `hint` TEXT DEFAULT NULL,
  `selections` TEXT DEFAULT NULL,
  `images` TEXT DEFAULT NULL,
  `main_image` TEXT DEFAULT NULL,
  `question_order` INTEGER DEFAULT NULL,
  `blanks_any_order` INTEGER NOT NULL DEFAULT 0,
  `words` TEXT DEFAULT NULL,
  `answers` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL,
  `deleted_at` DATETIME DEFAULT NULL,
  FOREIGN KEY (`assessment_id`) REFERENCES `assessments`(`assessment_id`)
);

-- Written on the device only; always shipped empty.
CREATE TABLE `answers` (
  `answer_id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `user_id` INTEGER NOT NULL,
  `assessmentId` INTEGER NOT NULL,
  `percentageScore` REAL DEFAULT NULL,
  `submittedAnswers` TEXT DEFAULT NULL,
  `draganddrop_data` TEXT DEFAULT NULL,
  `created_at` DATETIME DEFAULT NULL,
  `updated_at` DATETIME DEFAULT NULL
);

CREATE INDEX idx_syllabi_grade ON syllabi(grade_id);
CREATE INDEX idx_topics_syllabus ON topics(syllabus_id);
CREATE INDEX idx_subtopics_topic ON subtopics(topic_id);
CREATE INDEX idx_outcomes_subtopic ON outcomes(subtopic_id);
CREATE INDEX idx_lessons_outcome ON lessons(outcome_id);
CREATE INDEX idx_phases_lesson ON lesson_phases(lesson_id);
CREATE INDEX idx_lesson_texts_phase ON lesson_texts(lesson_phase_id);
CREATE INDEX idx_lesson_files_phase ON lesson_files(lesson_phase_id);
CREATE INDEX idx_lesson_assessments_phase ON lesson_assessments(lesson_phase_id);
CREATE INDEX idx_lesson_assessments_assessment ON lesson_assessments(assessment_id);
CREATE INDEX idx_questions_assessment ON questions(assessment_id);
