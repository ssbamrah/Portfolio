-- Least-privilege accounts for the case01 apps and the public portal (Rev 3 fixes 4-6).
-- Run as root after the schema files, with real passwords in place of CHANGE-ME.
-- Every account connects over the local socket except portal (TLS required from portal01).

-- Case Viewer, standard staff: youth-free view only; may change a few working columns;
-- may log phone cases; may set (never clear) the youth flag through the procedure.
CREATE USER IF NOT EXISTS 'caseapp_std'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-STD';
ALTER USER 'caseapp_std'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-STD';
GRANT SELECT, UPDATE (status, notes, assigned_to, vault_path, evidence_sha256) ON casedb.reports_standard TO 'caseapp_std'@'localhost';
GRANT INSERT (channel, victim_name, victim_contact, incident_type, description, attachment_name, attachment, attachment_sha256) ON casedb.reports TO 'caseapp_std'@'localhost';
GRANT INSERT ON casedb.case_audit TO 'caseapp_std'@'localhost';
-- Portal reports intake: read the list, set only the triage columns (never the report text).
GRANT SELECT, UPDATE (state, handled_by, handled_at, case_id, occ_id, dismiss_reason) ON casedb.portal_reports TO 'caseapp_std'@'localhost';
GRANT EXECUTE ON PROCEDURE casedb.flag_youth TO 'caseapp_std'@'localhost';

-- Case Viewer, GG-Youth-Cleared: the full table, including the youth flag.
CREATE USER IF NOT EXISTS 'caseapp_ycja'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-YCJA';
ALTER USER 'caseapp_ycja'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-YCJA';
GRANT SELECT, UPDATE (status, notes, assigned_to, vault_path, evidence_sha256, youth_flag) ON casedb.reports TO 'caseapp_ycja'@'localhost';
GRANT INSERT (channel, victim_name, victim_contact, incident_type, description, attachment_name, attachment, attachment_sha256) ON casedb.reports TO 'caseapp_ycja'@'localhost';
GRANT INSERT ON casedb.case_audit TO 'caseapp_ycja'@'localhost';
GRANT SELECT, UPDATE (state, handled_by, handled_at, case_id, occ_id, dismiss_reason) ON casedb.portal_reports TO 'caseapp_ycja'@'localhost';
GRANT EXECUTE ON PROCEDURE casedb.flag_youth TO 'caseapp_ycja'@'localhost';

-- Audit page (GG-Supervisors): read the audit trails, nothing else.
CREATE USER IF NOT EXISTS 'caseapp_audit'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-AUDIT';
ALTER USER 'caseapp_audit'@'localhost' IDENTIFIED BY 'CHANGE-ME-CASEAPP-AUDIT';
GRANT SELECT ON casedb.case_audit TO 'caseapp_audit'@'localhost';
GRANT SELECT ON rmsdb.rms_audit TO 'caseapp_audit'@'localhost';

-- Station Records, standard staff.
CREATE USER IF NOT EXISTS 'rmsapp_std'@'localhost' IDENTIFIED BY 'CHANGE-ME-RMSAPP-STD';
ALTER USER 'rmsapp_std'@'localhost' IDENTIFIED BY 'CHANGE-ME-RMSAPP-STD';
GRANT SELECT, UPDATE (status, referred_to, notes) ON rmsdb.rms_occurrences_standard TO 'rmsapp_std'@'localhost';
GRANT INSERT (taken_by, channel, person_name, person_contact, category, summary, youth_involved) ON rmsdb.rms_occurrences TO 'rmsapp_std'@'localhost';
GRANT SELECT, INSERT (created_by, priority, location, nature, details), UPDATE (status, assigned_to) ON rmsdb.rms_calls TO 'rmsapp_std'@'localhost';
GRANT INSERT ON rmsdb.rms_audit TO 'rmsapp_std'@'localhost';
GRANT EXECUTE ON PROCEDURE rmsdb.rms_flag_youth TO 'rmsapp_std'@'localhost';

-- Station Records, GG-Youth-Cleared.
CREATE USER IF NOT EXISTS 'rmsapp_ycja'@'localhost' IDENTIFIED BY 'CHANGE-ME-RMSAPP-YCJA';
ALTER USER 'rmsapp_ycja'@'localhost' IDENTIFIED BY 'CHANGE-ME-RMSAPP-YCJA';
GRANT SELECT, UPDATE (status, referred_to, notes, youth_involved) ON rmsdb.rms_occurrences TO 'rmsapp_ycja'@'localhost';
GRANT INSERT (taken_by, channel, person_name, person_contact, category, summary, youth_involved) ON rmsdb.rms_occurrences TO 'rmsapp_ycja'@'localhost';
GRANT SELECT, INSERT (created_by, priority, location, nature, details), UPDATE (status, assigned_to) ON rmsdb.rms_calls TO 'rmsapp_ycja'@'localhost';
GRANT INSERT ON rmsdb.rms_audit TO 'rmsapp_ycja'@'localhost';
GRANT EXECUTE ON PROCEDURE rmsdb.rms_flag_youth TO 'rmsapp_ycja'@'localhost';

-- Public portal (portal01, DMZ): may only add new reports to the Portal reports intake list,
-- over TLS, from its own address. It cannot read anything and cannot set the triage columns.
-- Since 2026-12-01 it no longer writes cases directly; staff create the case from the intake.
CREATE USER IF NOT EXISTS 'portal'@'172.16.20.10' IDENTIFIED BY 'CHANGE-ME-PORTAL' REQUIRE SSL;
ALTER USER 'portal'@'172.16.20.10' IDENTIFIED BY 'CHANGE-ME-PORTAL' REQUIRE SSL;
GRANT INSERT (portal_ref, source, category, location, occurred, narrative, contact, submitted_at, attachment_name, attachment, attachment_sha256) ON casedb.portal_reports TO 'portal'@'172.16.20.10';
-- The old direct INSERT on casedb.reports is taken away (no error if it is already gone).
DELIMITER //
BEGIN NOT ATOMIC
  DECLARE CONTINUE HANDLER FOR 1141, 1147 BEGIN END;
  REVOKE INSERT (channel, victim_name, victim_contact, incident_type, description, attachment_name, attachment, attachment_sha256, scan_result) ON casedb.reports FROM 'portal'@'172.16.20.10';
END//
DELIMITER ;

-- No anonymous accounts, no test database (mysql_secure_installation equivalent).
DELETE FROM mysql.global_priv WHERE User = '';
DROP DATABASE IF EXISTS test;
FLUSH PRIVILEGES;
