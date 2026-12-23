// Standalone control for files created below. No input database, interactive
// prompt, secret storage, or connection to the LINE app. Built only by verify.py.
#include "sqlite3mc_amalgamation.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <fcntl.h>
#include <unistd.h>
#include <CommonCrypto/CommonDigest.h>

// The whole directory is created by this process; the candidate has only
// a synthetic filename and is never supplied by a caller.
#define FIXTURE "00112233445566778899aabbccddeeff.edb"
#define REQUIRE(ok) do { if (!(ok)) { fprintf(stderr, "check failed at line %d\n", __LINE__); exit(1); } } while (0)
static const char marker[] = "CHECK-LOCAL-42-讀書會";
static const char query[] = "SELECT id, body FROM messages WHERE id IN (1, 2) ORDER BY id";
extern int check_fixture_query(sqlite3 *fixture, const char *engine);

typedef struct {
    int count;
    int ids[2];
    char bodies[2][sizeof(marker)];
} Sample;

static void stock_sqlite(const char *label, int encrypted) {
    // The shell command is constant. The runner supplies a clean environment.
    FILE *stream = popen("/usr/bin/sqlite3 -batch -init /dev/null -readonly " FIXTURE
                         " \"SELECT count(*) FROM messages\" 2>&1", "r");
    REQUIRE(stream != NULL);
    char reply[1024] = {0};
    size_t length = fread(reply, 1, sizeof(reply)-1, stream);
    int status = pclose(stream);
    REQUIRE(length > 0 && WIFEXITED(status));
    if (encrypted) {
        REQUIRE(WEXITSTATUS(status) != 0 && strstr(reply, "not a database"));
    } else {
        REQUIRE(WEXITSTATUS(status) == 0 && strcmp(reply, "3\n") == 0);
    }
    printf("%s: macOS sqlite3=%s\n", label, encrypted ? "not a database" : "3 rows");
}

static int collect(void *context, int cols, char **vals, char **names) {
    (void)names;
    Sample *rows = context;
    REQUIRE(rows->count < 2 && cols == 2 && vals[0] && vals[1]);
    REQUIRE(strlen(vals[1]) == sizeof(marker) - 1);
    rows->ids[rows->count] = atoi(vals[0]);
    memcpy(rows->bodies[rows->count], vals[1], sizeof(marker));
    ++rows->count;
    return 0;
}

static void digest(unsigned char *hash, int encrypted) {
    FILE *fp = fopen(FIXTURE, "rb");
    REQUIRE(fp);
    unsigned char data[65536];
    size_t length = fread(data, 1, sizeof(data), fp);
    REQUIRE(length >= 16 && feof(fp) && !ferror(fp) && fclose(fp) == 0);
    REQUIRE((memcmp(data, "SQLite format 3\0", 16) != 0) == encrypted);
    REQUIRE((memmem(data, length, marker, strlen(marker)) == NULL) == encrypted);
    REQUIRE(CC_SHA256(data, (CC_LONG)length, hash));
}

static void exercise(const char *label, int cipher) {
    unsigned char key[32], different[32], before[32], after[32];
    arc4random_buf(key, sizeof(key));
    arc4random_buf(different, sizeof(different));
    REQUIRE(memcmp(key, different, sizeof(key)) != 0);
    int fd = open(FIXTURE, O_CREAT|O_EXCL|O_RDWR|O_NOFOLLOW, 0600);
    REQUIRE(fd >= 0 && close(fd) == 0);
    sqlite3 *db = NULL;
    REQUIRE(sqlite3_open_v2(FIXTURE, &db, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK);
    if (cipher) {
        REQUIRE(sqlite3mc_config(db, "cipher", cipher) == cipher);
        REQUIRE(sqlite3_key(db, key, sizeof(key)) == SQLITE_OK);
    }
    REQUIRE(sqlite3_exec(db, "CREATE TABLE chats(account_id TEXT, chat_id TEXT, title TEXT);"
                         "INSERT INTO chats VALUES ('test','c7','讀書會');"
                         "CREATE TABLE messages(account_id TEXT, chat_id TEXT, id INTEGER PRIMARY KEY,"
                         "sent_at_seconds INTEGER, body TEXT);"
                         "INSERT INTO messages VALUES('test','c7',1,1750000000,'CHECK-LOCAL-42-讀書會'),"
                         "('test','c7',2,1750000000,'CHECK-LOCAL-42-讀書會'),"
                         "('test','c7',3,1749999999,'LINE-LOCAL-EXAMPLE-42');",
                         NULL, NULL, NULL) == SQLITE_OK);
    REQUIRE(sqlite3_close(db) == SQLITE_OK);
    digest(before, cipher != 0);
    stock_sqlite(label, cipher != 0);
    digest(after, cipher != 0);
    REQUIRE(memcmp(before, after, sizeof(after)) == 0);
    enum { NO_KEY, OTHER_KEY, ORIGINAL_KEY, REOPEN };
    const char *cases[] = {"no-key", "unrelated-key", "own-key", "own-key-again"};
    for (int test = NO_KEY; test <= (cipher ? REOPEN : NO_KEY); ++test) {
        Sample rows = {0};
        REQUIRE(sqlite3_open_v2(FIXTURE, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK);
        REQUIRE(sqlite3_db_readonly(db, "main") == 1);
        int rc = SQLITE_OK;
        if (test != NO_KEY) {
            REQUIRE(sqlite3mc_config(db, "cipher", cipher) == cipher);
            rc = sqlite3_key(db, test == OTHER_KEY ? different : key, sizeof(key));
        }
        if (rc == SQLITE_OK) rc = sqlite3_exec(db, query, collect, &rows, NULL);
        int readonly = sqlite3_exec(db, "DELETE FROM messages WHERE 0", NULL, NULL, NULL);
        printf("%s: %s rc=%d matched_rows=%d write_rc=%d\n", label,
               cases[test], rc, rows.count, readonly);
        if (cipher && test < ORIGINAL_KEY) {
            REQUIRE(rc == SQLITE_NOTADB && rows.count == 0);
        } else {
            REQUIRE(rc == SQLITE_OK && rows.count == 2 && readonly == SQLITE_READONLY);
            REQUIRE(sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON; BEGIN",
                                 NULL, NULL, NULL) == SQLITE_OK);
            REQUIRE(check_fixture_query(db, sqlite3_sourceid()) == 1);
            REQUIRE(sqlite3_get_autocommit(db) == 0);
            REQUIRE(sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL) == SQLITE_OK);
        }
        REQUIRE(sqlite3_close(db) == SQLITE_OK);
        digest(after, cipher != 0);
        REQUIRE(memcmp(before, after, sizeof(after)) == 0);
    }
    REQUIRE(unlink(FIXTURE) == 0);
    REQUIRE(memset_s(key, sizeof(key), 0, sizeof(key)) == 0);
    REQUIRE(memset_s(different, sizeof(different), 0, sizeof(different)) == 0);
}

int main(int argc, char **argv) {
    (void)argv;
    if (argc != 1) return 2;
    umask(077);
    char root[] = "./generated-XXXXXX";
    REQUIRE(mkdtemp(root) && chdir(root) == 0);
    printf("SQLite %s / %s\n", sqlite3_libversion(), sqlite3mc_version());
    exercise("plain", 0);
    const char *samples[] = {"aes128cbc", "aes256cbc"};
    for (int i = 0; i < 2; ++i) {
        int cipher = sqlite3mc_cipher_index(samples[i]);
        REQUIRE(cipher > 0);
        exercise(samples[i], cipher);
    }
    REQUIRE(chdir("..") == 0 && rmdir(root) == 0);
    puts("PASS: synthetic transaction, native preflight, history, hit/miss, read-only SHA-256");
    return 0;
}
