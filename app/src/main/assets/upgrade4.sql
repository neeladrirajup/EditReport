CREATE TEMP TABLE saved_takes AS SELECT * FROM Takes;
DROP TABLE Takes;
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
INSERT INTO Takes SELECT * FROM saved_takes;
DROP TABLE saved_takes;
CREATE INDEX idx_scene ON Takes(day_id,scene_number,take_number);
CREATE INDEX idx_visit ON Takes(visit_id);
CREATE INDEX idx_type ON Takes(shot_type_id);
CREATE INDEX idx_camera ON Takes(camera_id);
CREATE UNIQUE INDEX completed_clip ON Takes(day_id,camera_id,card_number,clip_number) WHERE card_number<>'' AND clip_number<>'';