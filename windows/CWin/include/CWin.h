// What the shared core needs from Windows, in a shape Swift can call without pulling in awkward headers.
#pragma once
#ifdef _WIN32
#include <stdint.h>
#include <stddef.h>

// The little that WordBook uses of the SQLite inside Windows. Its own header would bring all of windows.h along.
typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef void (*sqlite3_destructor_type)(void *);
#define SQLITE_OK 0
#define SQLITE_ROW 100
#define SQLITE_OPEN_READONLY 0x00000001
#define SQLITE_OPEN_URI 0x00000040
#define SQLITE_OPEN_NOMUTEX 0x00008000
int sqlite3_open_v2(const char *name, sqlite3 **db, int flags, const char *vfs);
int sqlite3_close(sqlite3 *db);
int sqlite3_prepare_v2(sqlite3 *db, const char *sql, int bytes, sqlite3_stmt **out, const char **tail);
int sqlite3_finalize(sqlite3_stmt *s);
int sqlite3_bind_text(sqlite3_stmt *s, int at, const char *text, int bytes, sqlite3_destructor_type d);
int sqlite3_step(sqlite3_stmt *s);
int sqlite3_column_count(sqlite3_stmt *s);
const unsigned char *sqlite3_column_text(sqlite3_stmt *s, int at);

// Text. Words or sentences of UTF-16 text as start/end pairs, through the ICU that is part of Windows.
// Returns how many pairs there are; only the first `room` are written.
int32_t cw_segments(int sentences, const uint16_t *text, int32_t length, int32_t *out, int32_t room);
// A guess at the encoding of old text files, as a Windows code page, 0 when there is none.
int32_t cw_guess_codepage(const uint8_t *bytes, int32_t length);
// Bytes in a code page to UTF-16. Returns the length, or -1 when some bytes do not fit it.
int32_t cw_decode(int32_t codepage, const uint8_t *bytes, int32_t length, uint16_t *out, int32_t room);

// Why the last call on this thread failed, in words. Returns the length.
int32_t cw_last_error(uint16_t *out, int32_t room);

// Numbers.
int cw_sha256(const void *data, size_t length, uint8_t out[32]);
int cw_random(void *out, size_t length);

// Files. 0 missing, 1 file, 2 folder, 3 link, 4 something else, -1 cannot be read. Cloud placeholders are ordinary files.
int cw_kind(const uint16_t *path);
int cw_replace(const uint16_t *from, const uint16_t *to);          // over what is there, on disk before it returns; 1 when done
int cw_free_name(const uint16_t *path);                             // removes a socket file; 1 when gone
uint64_t cw_process_started(uint32_t pid);                          // 0 when it is not running

// Secrets, in Windows Credential Manager.
int32_t cw_secret_read(const uint16_t *target, uint8_t *out, int32_t room);     // length, -1 when missing, -2 on error
int cw_secret_write(const uint16_t *target, const uint16_t *user, const uint8_t *data, int32_t length);
int cw_secret_delete(const uint16_t *target);

// Commands. No window ever shows, and stopping one stops everything it started.
typedef struct { void *process, *job; intptr_t in, out, err; uint32_t pid; } cw_command;
// `environment` is a block of NAME=value strings, or NULL to inherit. 0 when started, else the Windows error.
uint32_t cw_start(const uint16_t *exe, uint16_t *commandLine, const uint16_t *environment, const uint16_t *folder, cw_command *out);
int32_t cw_pipe_read(intptr_t pipe, void *out, int32_t room);       // 0 at the end
int32_t cw_pipe_write(intptr_t pipe, const void *data, int32_t length);
void cw_pipe_close(intptr_t pipe);
uint32_t cw_wait(cw_command *c, uint32_t milliseconds, uint32_t *status);        // 0 when it ended
void cw_kill(cw_command *c);
void cw_release(cw_command *c);
int32_t cw_search_path(const uint16_t *name, uint16_t *out, int32_t room);

// Sockets. A socket is a small number here, as it is everywhere else. Errors: cw_error() gives the WSA code.
int cw_error(void);
int32_t cw_connect_local(const char *path);
int32_t cw_listen_local(const char *path, int backlog);
int32_t cw_listen_loopback(uint16_t *port);
int32_t cw_accept(int32_t s, int32_t milliseconds);                  // -1 on error, -2 when nobody came
int cw_gone(int32_t s);                                             // whether the other end has hung up
int32_t cw_read(int32_t fd, void *out, int32_t room);               // a socket, or stdin
int32_t cw_write(int32_t fd, const void *data, int32_t length);
void cw_shutdown(int32_t s);
void cw_shutdown_write(int32_t s);
void cw_close(int32_t s);
void cw_timeout(int32_t s, int reading, int seconds);
intptr_t cw_lock_file(const uint16_t *path);                        // held until closed or the process ends; -1 when taken
void cw_unlock_file(intptr_t h);
void cw_binary_stdio(void);
int cw_open_app(const uint16_t *exe, const uint16_t *arguments);

// The main queue of the Swift side when the program belongs to somebody else: the calling thread becomes its main thread, for good.
void cw_run_main_queue(void);
#endif
