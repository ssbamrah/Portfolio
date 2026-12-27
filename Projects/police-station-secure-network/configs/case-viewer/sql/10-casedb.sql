-- casedb: Cyber Crime Unit case reports (Rev 2 database + Rev 3 fixes 4-6).
-- Run as root on case01. Safe to re-run: tables are created only once,
-- the view and the procedure are replaced. Their DEFINER is root@localhost.

CREATE DATABASE IF NOT EXISTS casedb CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE casedb;

-- One row per report from the public portal (channel web) or taken by phone in the unit.
CREATE TABLE IF NOT EXISTS reports (
  case_id           INT UNSIGNED NOT NULL AUTO_INCREMENT,
  received_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  channel           ENUM('web','phone','walk_in','email','referral') NOT NULL,
  victim_name       VARCHAR(120) NOT NULL,
  victim_contact    VARCHAR(160) NOT NULL,
  incident_type     VARCHAR(40) NOT NULL,
  description       TEXT NOT NULL,
  youth_flag        TINYINT(1) NOT NULL DEFAULT 0,
  attachment_name   VARCHAR(200) NULL,
  attachment        LONGBLOB NULL,
  attachment_sha256 CHAR(64) NULL,
  scan_result       VARCHAR(40) NULL,
  status            ENUM('new','assigned','investigating','closed') NOT NULL DEFAULT 'new',
  assigned_to       VARCHAR(64) NULL,
  vault_path        VARCHAR(255) NULL,
  evidence_sha256   CHAR(64) NULL,
  notes             TEXT NULL,
  updated_at        DATETIME NULL ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (case_id),
  KEY idx_reports_status (status),
  KEY idx_reports_youth (youth_flag)
) ENGINE=InnoDB;

-- How a report reached the unit. web = public portal only (portal01); the others are taken by
-- staff in the Case Viewer. Widened from web/phone on 2026-11-21; re-running this is harmless.
ALTER TABLE reports MODIFY channel ENUM('web','phone','walk_in','email','referral') NOT NULL;

-- Who did what to which case (BR-16). The app accounts may only INSERT here.
CREATE TABLE IF NOT EXISTS case_audit (
  audit_id   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  ts         DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  ad_user    VARCHAR(64) NOT NULL,
  source_ip  VARCHAR(45) NOT NULL,
  case_id    INT UNSIGNED NULL,
  action     ENUM('create','view','download','update','assign','close','flag_youth','unflag_youth','denied') NOT NULL,
  detail     VARCHAR(255) NULL,
  hash_check ENUM('match','mismatch','n/a') NOT NULL DEFAULT 'n/a',
  PRIMARY KEY (audit_id),
  KEY idx_audit_case (case_id),
  KEY idx_audit_ts (ts)
) ENGINE=InnoDB;

-- 'triage' (2026-12-01): Portal reports actions that are not tied to one case (sent to Station
-- Records, dismissed, moved back to the intake list). Re-running this is harmless.
ALTER TABLE case_audit MODIFY action ENUM('create','view','download','update','assign','close','flag_youth','unflag_youth','denied','triage') NOT NULL;

-- Portal reports intake (2026-12-01). The public portal's
-- forwarder on portal01 only INSERTs the intake columns here; staff then make a cyber case,
-- send it to Station Records, or dismiss it (the triage columns, set by the app only).
CREATE TABLE IF NOT EXISTS portal_reports (
  intake_id         INT UNSIGNED NOT NULL AUTO_INCREMENT,
  received_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  portal_ref        VARCHAR(20) NOT NULL,
  source            ENUM('web','phone') NOT NULL,
  category          VARCHAR(40) NOT NULL,
  location          VARCHAR(160) NULL,
  occurred          VARCHAR(32) NULL,
  narrative         TEXT NOT NULL,
  contact           VARCHAR(160) NULL,
  submitted_at      VARCHAR(32) NULL,
  attachment_name   VARCHAR(200) NULL,
  attachment        LONGBLOB NULL,
  attachment_sha256 CHAR(64) NULL,
  state             ENUM('new','case','station','dismissed') NOT NULL DEFAULT 'new',
  handled_by        VARCHAR(64) NULL,
  handled_at        DATETIME NULL,
  case_id           INT UNSIGNED NULL,
  occ_id            INT UNSIGNED NULL,
  dismiss_reason    VARCHAR(160) NULL,
  PRIMARY KEY (intake_id),
  UNIQUE KEY uq_portal_ref (portal_ref),
  KEY idx_portal_state (state)
) ENGINE=InnoDB;

-- Standard staff never see youth (YCJA) records: they only get this view.
-- WITH CHECK OPTION stops an update through the view from producing a row the view hides.
CREATE OR REPLACE ALGORITHM=MERGE SQL SECURITY DEFINER VIEW reports_standard AS
  SELECT case_id, received_at, channel, victim_name, victim_contact, incident_type, description,
         youth_flag, attachment_name, attachment, attachment_sha256, scan_result, status,
         assigned_to, vault_path, evidence_sha256, notes, updated_at
    FROM reports
   WHERE youth_flag = 0
  WITH CASCADED CHECK OPTION;

-- Anyone with case access may mark a case as youth (it then leaves their view). The procedure
-- can only SET the flag, never clear it, and always writes the audit row itself.
DELIMITER //
CREATE OR REPLACE PROCEDURE flag_youth(IN p_case_id INT UNSIGNED, IN p_ad_user VARCHAR(64), IN p_source_ip VARCHAR(45))
  SQL SECURITY DEFINER
  MODIFIES SQL DATA
BEGIN
  UPDATE reports SET youth_flag = 1 WHERE case_id = p_case_id AND youth_flag = 0;
  IF ROW_COUNT() = 1 THEN
    INSERT INTO case_audit (ad_user, source_ip, case_id, action, detail)
    VALUES (p_ad_user, p_source_ip, p_case_id, 'flag_youth', 'youth_flag set to 1');
  END IF;
END//
DELIMITER ;
