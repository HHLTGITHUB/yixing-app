-- 忆行 APP 数据与若依 sys_user 管理员数据分开
-- 仅在新建的 yixing 数据库初始化，时间统一写入 UTC
CREATE TABLE app_user (
    id CHAR(36) NOT NULL COMMENT 'APP 用户 UUID',
    nickname VARCHAR(64) NOT NULL DEFAULT '' COMMENT '用户昵称',
    status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE' COMMENT '账号状态',
    created_at DATETIME(3) NOT NULL,
    updated_at DATETIME(3) NOT NULL,
    deleted_at DATETIME(3) NULL,
    PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='APP 用户';

CREATE TABLE app_identity (
    id CHAR(36) NOT NULL,
    user_id CHAR(36) NOT NULL,
    provider VARCHAR(16) NOT NULL COMMENT 'PHONE APPLE WECHAT',
    subject VARCHAR(191) NOT NULL COMMENT '提供方验证后的稳定身份',
    created_at DATETIME(3) NOT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_identity_provider_subject (provider, subject),
    KEY idx_identity_user (user_id),
    CONSTRAINT fk_identity_user FOREIGN KEY (user_id) REFERENCES app_user (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='APP 登录身份';

CREATE TABLE travel_trip (
    id CHAR(36) NOT NULL COMMENT '客户端生成的稳定 UUID',
    owner_id CHAR(36) NOT NULL,
    title VARCHAR(120) NOT NULL,
    status VARCHAR(16) NOT NULL COMMENT 'ACTIVE PAUSED ENDED',
    time_zone VARCHAR(64) NOT NULL COMMENT '旅程展示用 IANA 时区',
    started_at DATETIME(3) NOT NULL,
    ended_at DATETIME(3) NULL,
    version BIGINT NOT NULL DEFAULT 1 COMMENT '同步版本',
    created_at DATETIME(3) NOT NULL,
    updated_at DATETIME(3) NOT NULL,
    deleted_at DATETIME(3) NULL,
    PRIMARY KEY (id),
    KEY idx_trip_owner_updated (owner_id, updated_at, id),
    CONSTRAINT fk_trip_owner FOREIGN KEY (owner_id) REFERENCES app_user (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='旅行';

CREATE TABLE travel_event (
    id CHAR(36) NOT NULL,
    trip_id CHAR(36) NOT NULL,
    place_name VARCHAR(200) NOT NULL,
    category VARCHAR(16) NOT NULL COMMENT 'SIGHT FOOD STAY OTHER',
    source VARCHAR(16) NOT NULL COMMENT 'AUTO MANUAL',
    confirmation VARCHAR(16) NOT NULL COMMENT 'SUGGESTED CONFIRMED',
    latitude DECIMAL(10,7) NULL,
    longitude DECIMAL(10,7) NULL,
    coordinate_system VARCHAR(16) NOT NULL DEFAULT 'WGS84',
    arrived_at DATETIME(3) NOT NULL,
    departed_at DATETIME(3) NULL,
    memo TEXT NULL,
    review TEXT NULL,
    version BIGINT NOT NULL DEFAULT 1,
    updated_at DATETIME(3) NOT NULL,
    deleted_at DATETIME(3) NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_event_trip (id, trip_id),
    KEY idx_event_trip_time (trip_id, arrived_at, id),
    CONSTRAINT fk_event_trip FOREIGN KEY (trip_id) REFERENCES travel_trip (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='地点事件';

CREATE TABLE travel_track_point (
    id CHAR(36) NOT NULL,
    trip_id CHAR(36) NOT NULL,
    recorded_at DATETIME(3) NOT NULL,
    latitude DECIMAL(10,7) NOT NULL,
    longitude DECIMAL(10,7) NOT NULL,
    accuracy_meters FLOAT NOT NULL,
    coordinate_system VARCHAR(16) NOT NULL DEFAULT 'WGS84',
    PRIMARY KEY (id),
    KEY idx_track_trip_time (trip_id, recorded_at, id),
    CONSTRAINT fk_track_trip FOREIGN KEY (trip_id) REFERENCES travel_trip (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='原始轨迹点';

CREATE TABLE travel_media (
    id CHAR(36) NOT NULL,
    trip_id CHAR(36) NOT NULL,
    event_id CHAR(36) NOT NULL,
    media_type VARCHAR(16) NOT NULL COMMENT 'IMAGE VIDEO',
    object_key VARCHAR(512) NOT NULL COMMENT '私有对象标识，不存公开地址',
    byte_size BIGINT NOT NULL,
    content_type VARCHAR(100) NOT NULL,
    captured_at DATETIME(3) NULL,
    sort_order INT NOT NULL DEFAULT 0,
    version BIGINT NOT NULL DEFAULT 1,
    updated_at DATETIME(3) NOT NULL,
    deleted_at DATETIME(3) NULL,
    PRIMARY KEY (id),
    KEY idx_media_event (event_id, trip_id, sort_order),
    CONSTRAINT fk_media_event_trip FOREIGN KEY (event_id, trip_id) REFERENCES travel_event (id, trip_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='地点媒体';

CREATE TABLE app_schema_history (
    version INT NOT NULL,
    description VARCHAR(200) NOT NULL,
    installed_at DATETIME(3) NOT NULL,
    PRIMARY KEY (version)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='APP 数据库初始化版本';

INSERT INTO app_schema_history VALUES (1, 'app_foundation', UTC_TIMESTAMP(3));
