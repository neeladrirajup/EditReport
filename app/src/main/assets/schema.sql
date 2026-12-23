PRAGMA foreign_keys=ON;
CREATE TABLE Projects(
 id TEXT PRIMARY KEY NOT NULL, position INTEGER NOT NULL UNIQUE,
 name TEXT NOT NULL, production TEXT, director TEXT, dop TEXT,
 archived INTEGER NOT NULL CHECK(archived IN (0,1)), sample INTEGER NOT NULL CHECK(sample IN (0,1)),
 extra TEXT
);
CREATE TABLE ShootingDays(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 position INTEGER NOT NULL, shooting_date TEXT NOT NULL CHECK(length(shooting_date)=10 AND shooting_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' AND shooting_date>='0001-01-01' AND date(shooting_date,'+0 days') IS shooting_date),
 prepared_by TEXT, extra TEXT, UNIQUE(project_id,shooting_date), UNIQUE(project_id,position), UNIQUE(id,project_id)
);
CREATE TABLE Locations(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 name TEXT NOT NULL, UNIQUE(project_id,name), UNIQUE(id,project_id)
);
CREATE TABLE LocationVisits(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL, day_id TEXT NOT NULL, location_id TEXT NOT NULL,
 position INTEGER NOT NULL, arrived_ms INTEGER, extra TEXT,
 UNIQUE(day_id,position), UNIQUE(id,day_id,project_id),
 FOREIGN KEY(day_id,project_id) REFERENCES ShootingDays(id,project_id) DEFERRABLE INITIALLY DEFERRED,
 FOREIGN KEY(location_id,project_id) REFERENCES Locations(id,project_id) DEFERRABLE INITIALLY DEFERRED
);
CREATE TABLE Cameras(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 name TEXT NOT NULL, position INTEGER, UNIQUE(project_id,name), UNIQUE(id,project_id), UNIQUE(project_id,position)
);
CREATE TABLE ShotTypes(id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL UNIQUE);
CREATE TABLE Takes(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL, day_id TEXT NOT NULL, visit_id TEXT NOT NULL,
 camera_id TEXT NOT NULL, shot_type_id TEXT REFERENCES ShotTypes(id) DEFERRABLE INITIALLY DEFERRED,
 position INTEGER NOT NULL, scene_number TEXT NOT NULL, take_number TEXT NOT NULL,
 card_number TEXT NOT NULL COLLATE NOCASE, clip_number TEXT NOT NULL COLLATE NOCASE,
 description TEXT, comments TEXT, recorded_time TEXT, extra TEXT,
 UNIQUE(day_id,position), UNIQUE(day_id,camera_id,card_number,clip_number),
 FOREIGN KEY(visit_id,day_id,project_id) REFERENCES LocationVisits(id,day_id,project_id) DEFERRABLE INITIALLY DEFERRED,
 FOREIGN KEY(camera_id,project_id) REFERENCES Cameras(id,project_id) DEFERRABLE INITIALLY DEFERRED
);
CREATE TABLE Drafts(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 day_id TEXT REFERENCES ShootingDays(id) DEFERRABLE INITIALLY DEFERRED,
 take_id TEXT REFERENCES Takes(id) DEFERRABLE INITIALLY DEFERRED,
 scene_number TEXT, take_number TEXT, camera TEXT, card_number TEXT, clip_number TEXT,
 shot_type TEXT, description TEXT, comments TEXT, extra TEXT
);
CREATE TABLE Settings(
 id TEXT PRIMARY KEY NOT NULL CHECK(id='app'), current_project TEXT REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 day_start TEXT NOT NULL, carry INTEGER NOT NULL CHECK(carry IN (0,1)), remind INTEGER,
 reminder_time TEXT, reminded_date TEXT, saved_ms INTEGER, last_backup_ms INTEGER, extra TEXT,
 revision INTEGER NOT NULL CHECK(revision>0)
);
CREATE TABLE BackupHistory(
 id INTEGER PRIMARY KEY, event_ms INTEGER NOT NULL,
 event TEXT NOT NULL CHECK(event IN ('backup_requested','restore','migration'))
);
CREATE INDEX idx_scene ON Takes(day_id,scene_number,take_number);
CREATE INDEX idx_visit ON Takes(visit_id);
CREATE INDEX idx_type ON Takes(shot_type_id);
CREATE INDEX idx_camera ON Takes(camera_id);
CREATE INDEX idx_location ON LocationVisits(location_id);
CREATE INDEX idx_draft ON Drafts(project_id,day_id);
CREATE INDEX idx_history ON BackupHistory(event_ms);
