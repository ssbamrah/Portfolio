-- rmsdb: Station Records (walk-in and phone occurrences) and calls for service (Rev 3, BR-21).
-- Same youth pattern as casedb: standard staff use a view without youth records.

CREATE DATABASE IF NOT EXISTS rmsdb CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE rmsdb;

CREATE TABLE IF NOT EXISTS rms_occurrences (
  occ_id          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  reported_at     DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  taken_by        VARCHAR(64) NOT NULL,
  channel         ENUM('walk_in','phone') NOT NULL,
  person_name     VARCHAR(120) NOT NULL,
  person_contact  VARCHAR(160) NOT NULL,
  category        VARCHAR(40) NOT NULL,
  summary         TEXT NOT NULL,
  youth_involved  TINYINT(1) NOT NULL DEFAULT 0,
  status          ENUM('open','referred','closed') NOT NULL DEFAULT 'open',
  referred_to     VARCHAR(80) NULL,
  notes           TEXT NULL,
  updated_at      DATETIME NULL ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (occ_id),
  KEY idx_occ_status (status),
  KEY idx_occ_youth (youth_involved)
) ENGINE=InnoDB;

-- 'web' (2026-12-01): occurrences sent over from the public portal's intake list in the Case
-- Viewer (Portal reports). Re-running this is harmless.
ALTER TABLE rms_occurrences MODIFY channel ENUM('walk_in','phone','web') NOT NULL;

CREATE TABLE IF NOT EXISTS rms_calls (
  call_id      INT UNSIGNED NOT NULL AUTO_INCREMENT,
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  created_by   VARCHAR(64) NOT NULL,
  priority     TINYINT UNSIGNED NOT NULL DEFAULT 3,
  location     VARCHAR(200) NOT NULL,
  nature       VARCHAR(120) NOT NULL,
  details      TEXT NULL,
  status       ENUM('pending','assigned','on_scene','cleared') NOT NULL DEFAULT 'pending',
  assigned_to  VARCHAR(64) NULL,
  updated_at   DATETIME NULL ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (call_id),
  KEY idx_calls_status (status),
  CONSTRAINT chk_calls_priority CHECK (priority BETWEEN 1 AND 3)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS rms_audit (
  audit_id   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  ts         DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  ad_user    VARCHAR(64) NOT NULL,
  source_ip  VARCHAR(45) NOT NULL,
  record     ENUM('occurrence','call') NOT NULL,
  record_id  INT UNSIGNED NULL,
  action     ENUM('create','view','update','assign','status','flag_youth','denied') NOT NULL,
  detail     VARCHAR(255) NULL,
  PRIMARY KEY (audit_id),
  KEY idx_rmsaudit_rec (record, record_id),
  KEY idx_rmsaudit_ts (ts)
) ENGINE=InnoDB;

CREATE OR REPLACE ALGORITHM=MERGE SQL SECURITY DEFINER VIEW rms_occurrences_standard AS
  SELECT occ_id, reported_at, taken_by, channel, person_name, person_contact, category, summary,
         youth_involved, status, referred_to, notes, updated_at
    FROM rms_occurrences
   WHERE youth_involved = 0
  WITH CASCADED CHECK OPTION;

DELIMITER //
CREATE OR REPLACE PROCEDURE rms_flag_youth(IN p_occ_id INT UNSIGNED, IN p_ad_user VARCHAR(64), IN p_source_ip VARCHAR(45))
  SQL SECURITY DEFINER
  MODIFIES SQL DATA
BEGIN
  UPDATE rms_occurrences SET youth_involved = 1 WHERE occ_id = p_occ_id AND youth_involved = 0;
  IF ROW_COUNT() = 1 THEN
    INSERT INTO rms_audit (ad_user, source_ip, record, record_id, action, detail)
    VALUES (p_ad_user, p_source_ip, 'occurrence', p_occ_id, 'flag_youth', 'youth_involved set to 1');
  END IF;
END//
DELIMITER ;
