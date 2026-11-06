package com.studenthub.modules.pdm.repository;

import com.studenthub.modules.pdm.PdmException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.*;

@Repository
public class PdmRepository {
    /** Never serialize a persistence row into an API response. */
    public record Connection(Long userId, String pdmUserId, String revision, String credentialCipher,
                             String profileJson, String status, Instant connectedAt, Instant lastValidatedAt, Instant lastSyncedAt) {
        @Override public String toString() { return "PdmConnection[redacted]"; }
    }
    private final JdbcTemplate jdbc;
    public PdmRepository(JdbcTemplate jdbc) { this.jdbc = jdbc; }
    public Optional<Connection> find(Long userId) {
        return jdbc.query("SELECT * FROM pdm_connection WHERE user_id=?", (rs, n) -> new Connection(rs.getLong("user_id"),
                rs.getString("pdm_user_id"), rs.getString("revision"), rs.getString("credential_cipher"), rs.getString("profile_json"),
                rs.getString("connection_status"), rs.getTimestamp("connected_at").toInstant(), rs.getTimestamp("last_validated_at").toInstant(),
                rs.getTimestamp("last_synced_at") == null ? null : rs.getTimestamp("last_synced_at").toInstant()), userId).stream().findFirst();
    }
    @Transactional
    public void save(Connection next, Connection old) {
        if (old == null) {
            try { jdbc.update("INSERT INTO pdm_connection(user_id,pdm_user_id,revision,credential_cipher,profile_json,connection_status,connected_at,last_validated_at) VALUES(?,?,?,?,?,?,?,?)",
                    next.userId(), next.pdmUserId(), next.revision(), next.credentialCipher(), next.profileJson(), next.status(), Timestamp.from(next.connectedAt()), Timestamp.from(next.lastValidatedAt())); }
            catch (DuplicateKeyException e) { throw PdmException.conflict(); }
        } else if (jdbc.update("UPDATE pdm_connection SET pdm_user_id=?,revision=?,credential_cipher=?,profile_json=?,connection_status=?,connected_at=?,last_validated_at=?,last_synced_at=NULL WHERE user_id=? AND revision=?",
                next.pdmUserId(), next.revision(), next.credentialCipher(), next.profileJson(), next.status(), Timestamp.from(next.connectedAt()), Timestamp.from(next.lastValidatedAt()), next.userId(), old.revision()) != 1) throw PdmException.conflict();
        if (old != null && !old.pdmUserId().equals(next.pdmUserId())) jdbc.update("DELETE FROM pdm_notification_read WHERE user_id=?", next.userId());
        jdbc.update("DELETE FROM pdm_record_ref WHERE user_id=?", next.userId());
    }
    public void state(Connection c, String state) {
        if ("REAUTH_REQUIRED".equals(state)) jdbc.update("UPDATE pdm_connection SET connection_status=?,credential_cipher=NULL WHERE user_id=? AND revision=?", state, c.userId(), c.revision());
        else jdbc.update("UPDATE pdm_connection SET connection_status=? WHERE user_id=? AND revision=?", state, c.userId(), c.revision());
    }
    public void synced(Connection c, Instant now) {
        if (jdbc.update("UPDATE pdm_connection SET connection_status='CONNECTED',last_validated_at=?,last_synced_at=? WHERE user_id=? AND revision=?", Timestamp.from(now), Timestamp.from(now), c.userId(), c.revision()) != 1) throw PdmException.conflict();
    }
    public Set<String> readIds(Connection c) {
        return new HashSet<>(jdbc.query("SELECT notification_id FROM pdm_notification_read WHERE user_id=? AND pdm_user_id=?", (rs, n) -> rs.getString(1), c.userId(), c.pdmUserId()));
    }
    public void markRead(Connection c, String id) {
        try { jdbc.update("INSERT INTO pdm_notification_read(user_id,pdm_user_id,notification_id,read_at) VALUES(?,?,?,?)", c.userId(), c.pdmUserId(), id, Timestamp.from(Instant.now())); }
        catch (DuplicateKeyException e) { /* An already-read notification stays read. */ }
    }
    public void rememberRecord(Connection c, String id, String period, String startDate) {
        try { jdbc.update("INSERT INTO pdm_record_ref(user_id,revision,record_id,period,start_date) VALUES(?,?,?,?,?)", c.userId(), c.revision(), id, period, startDate); }
        catch (DuplicateKeyException e) { /* Repeated listing of the same record. */ }
    }
    public Optional<String> recordDate(Connection c, String id, String period) {
        return jdbc.query("SELECT start_date FROM pdm_record_ref WHERE user_id=? AND revision=? AND record_id=? AND period=?", (rs, n) -> rs.getString(1), c.userId(), c.revision(), id, period).stream().filter(Objects::nonNull).findFirst();
    }
    @Transactional public void disconnect(Long userId) {
        jdbc.update("DELETE FROM pdm_record_ref WHERE user_id=?", userId);
        jdbc.update("DELETE FROM pdm_notification_read WHERE user_id=?", userId);
        jdbc.update("DELETE FROM pdm_connection WHERE user_id=?", userId);
    }
}
