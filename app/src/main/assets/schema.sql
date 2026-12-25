PRAGMA foreign_keys=ON;
CREATE TABLE Projects(
 id TEXT PRIMARY KEY NOT NULL, position INTEGER NOT NULL UNIQUE,
 name TEXT NOT NULL, production TEXT, director TEXT, dop TEXT,
 archived INTEGER NOT NULL CHECK(archived IN (0,1)), sample INTEGER NOT NULL CHECK(sample IN (0,1))
);
CREATE TABLE ShootingDays(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 position INTEGER NOT NULL, shooting_date TEXT NOT NULL CHECK(length(shooting_date)=10 AND shooting_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' AND shooting_date>='0001-01-01' AND date(shooting_date,'+0 days') IS shooting_date),
 prepared_by TEXT, UNIQUE(project_id,shooting_date), UNIQUE(project_id,position), UNIQUE(id,project_id)
);
CREATE TABLE Locations(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 name TEXT NOT NULL, UNIQUE(project_id,name), UNIQUE(id,project_id)
);
CREATE TABLE LocationVisits(
 id TEXT PRIMARY KEY NOT NULL, project_id TEXT NOT NULL, day_id TEXT NOT NULL, location_id TEXT NOT NULL,
 position INTEGER NOT NULL, arrived_ms INTEGER,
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
 description TEXT, comments TEXT, recorded_time TEXT,
 UNIQUE(day_id,position),
 FOREIGN KEY(visit_id,day_id,project_id) REFERENCES LocationVisits(id,day_id,project_id) DEFERRABLE INITIALLY DEFERRED,
 FOREIGN KEY(camera_id,project_id) REFERENCES Cameras(id,project_id) DEFERRABLE INITIALLY DEFERRED
);
CREATE TABLE Drafts(
 id TEXT PRIMARY KEY NOT NULL, draft_key TEXT NOT NULL UNIQUE, project_id TEXT REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 day_id TEXT REFERENCES ShootingDays(id) DEFERRABLE INITIALLY DEFERRED,
 take_id TEXT REFERENCES Takes(id) DEFERRABLE INITIALLY DEFERRED,
 scene_number TEXT, take_number TEXT, camera TEXT, card_number TEXT, clip_number TEXT,
 shot_type TEXT, description TEXT, comments TEXT
);
CREATE TABLE Settings(
 id TEXT PRIMARY KEY NOT NULL CHECK(id='app'), current_project TEXT REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 day_start TEXT NOT NULL, carry INTEGER NOT NULL CHECK(carry IN (0,1)), remind INTEGER,
 reminder_time TEXT, reminded_date TEXT, saved_ms INTEGER, last_backup_ms INTEGER,
 revision INTEGER NOT NULL CHECK(revision>0)
);
CREATE TABLE BackupHistory(
 id INTEGER PRIMARY KEY, event_ms INTEGER NOT NULL,
 event TEXT NOT NULL CHECK(event IN ('backup_requested','backup_saved','restore','migration'))
);
CREATE INDEX idx_scene ON Takes(day_id,scene_number,take_number);
CREATE INDEX idx_visit ON Takes(visit_id);
CREATE INDEX idx_type ON Takes(shot_type_id);
CREATE INDEX idx_camera ON Takes(camera_id);
CREATE INDEX idx_location ON LocationVisits(location_id);
CREATE INDEX idx_draft ON Drafts(project_id,day_id);
CREATE INDEX idx_history ON BackupHistory(event_ms);

CREATE TABLE Attributes(
 id TEXT PRIMARY KEY NOT NULL,
 project_id TEXT REFERENCES Projects(id) DEFERRABLE INITIALLY DEFERRED,
 day_id TEXT REFERENCES ShootingDays(id) DEFERRABLE INITIALLY DEFERRED,
 visit_id TEXT REFERENCES LocationVisits(id) DEFERRABLE INITIALLY DEFERRED,
 take_id TEXT REFERENCES Takes(id) DEFERRABLE INITIALLY DEFERRED,
 draft_id TEXT REFERENCES Drafts(id) DEFERRABLE INITIALLY DEFERRED,
 settings_id TEXT REFERENCES Settings(id) DEFERRABLE INITIALLY DEFERRED,
 parent_id TEXT REFERENCES Attributes(id) DEFERRABLE INITIALLY DEFERRED,
 field_name TEXT NOT NULL, value_type TEXT NOT NULL CHECK(value_type IN ('string','number','boolean','null','array','object')),
 text_value TEXT, number_value REAL, bool_value INTEGER CHECK(bool_value IN (0,1)),
 CHECK ((project_id IS NOT NULL)+(day_id IS NOT NULL)+(visit_id IS NOT NULL)+(take_id IS NOT NULL)+(draft_id IS NOT NULL)+(settings_id IS NOT NULL)+(parent_id IS NOT NULL)=1),
 CHECK ((value_type='string')=(text_value IS NOT NULL) AND (value_type='number')=(number_value IS NOT NULL) AND (value_type='boolean')=(bool_value IS NOT NULL))
);
CREATE UNIQUE INDEX attr_parent ON Attributes(parent_id,field_name);
CREATE INDEX attr_settings ON Attributes(settings_id);
CREATE INDEX attr_project ON Attributes(project_id);
CREATE INDEX attr_take ON Attributes(take_id);
CREATE INDEX attr_day ON Attributes(day_id);
CREATE INDEX attr_visit ON Attributes(visit_id);
CREATE INDEX attr_draft ON Attributes(draft_id);

CREATE UNIQUE INDEX completed_clip ON Takes(day_id,camera_id,card_number,clip_number) WHERE card_number<>'' AND clip_number<>'';
