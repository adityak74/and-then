#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define _CRT_SECURE_NO_WARNINGS
#include <winsock2.h>
#include <ws2tcpip.h>
#include <afunix.h>
#include <windows.h>
#include <bcrypt.h>
#include <wincred.h>
#include <icu.h>
#include <fcntl.h>
#include <io.h>
#include <stdlib.h>
#include <string.h>
#include "CWin.h"

// MARK: Text

int32_t cw_segments(int sentences, const uint16_t *text, int32_t length, int32_t *out, int32_t room) {
  UErrorCode e = U_ZERO_ERROR;
  UBreakIterator *b = ubrk_open(sentences ? UBRK_SENTENCE : UBRK_WORD, "", (const UChar *)text, length, &e);
  if (U_FAILURE(e) || !b) return 0;
  int32_t n = 0, from = ubrk_first(b);
  for (int32_t to = ubrk_next(b); to != UBRK_DONE; from = to, to = ubrk_next(b)) {
    if (!sentences && ubrk_getRuleStatus(b) < UBRK_WORD_NONE_LIMIT) continue;
    if (n < room) { out[2 * n] = from; out[2 * n + 1] = to; }
    n++;
  }
  ubrk_close(b);
  return n;
}

int32_t cw_guess_codepage(const uint8_t *bytes, int32_t length) {
  UErrorCode e = U_ZERO_ERROR;
  UCharsetDetector *d = ucsdet_open(&e);
  if (U_FAILURE(e)) return 0;
  int32_t page = 0;
  ucsdet_setText(d, (const char *)bytes, length, &e);
  const UCharsetMatch *m = ucsdet_detect(d, &e);
  if (U_SUCCESS(e) && m) {
    const char *name = ucsdet_getName(m, &e);
    static const struct { const char *name; int32_t page; } known[] = {
      {"Shift_JIS", 932}, {"EUC-JP", 20932}, {"ISO-2022-JP", 50220}, {"GB18030", 54936}, {"Big5", 950}, {"EUC-KR", 949}, {"ISO-2022-KR", 50225},
      {"KOI8-R", 20866}, {"windows-1251", 1251}, {"windows-1250", 1250}, {"windows-1252", 1252}, {"windows-1253", 1253}, {"windows-1254", 1254}, {"windows-1255", 1255},
      {"windows-1256", 1256}, {"IBM866", 866}, {"ISO-8859-1", 1252}, {"ISO-8859-2", 28592}, {"ISO-8859-5", 28595}, {"ISO-8859-6", 28596}, {"ISO-8859-7", 28597},
      {"ISO-8859-8", 28598}, {"ISO-8859-8-I", 28598}, {"ISO-8859-9", 1254}};
    if (U_SUCCESS(e) && name) for (size_t i = 0; i < sizeof known / sizeof *known; i++) if (!strcmp(name, known[i].name)) page = known[i].page;
  }
  ucsdet_close(d);
  return page;
}
int32_t cw_decode(int32_t codepage, const uint8_t *bytes, int32_t length, uint16_t *out, int32_t room) {
  // A few pages do not take the flag that refuses bad bytes.
  int n = MultiByteToWideChar(codepage, MB_ERR_INVALID_CHARS, (const char *)bytes, length, (wchar_t *)out, room);
  if (!n && GetLastError() == ERROR_INVALID_FLAGS) n = MultiByteToWideChar(codepage, 0, (const char *)bytes, length, (wchar_t *)out, room);
  return n ? n : length ? -1 : 0;
}

int32_t cw_last_error(uint16_t *out, int32_t room) {
  DWORD e = GetLastError();
  return (int32_t)FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, e, 0, (LPWSTR)out, room, NULL);
}

// MARK: Numbers

int cw_sha256(const void *data, size_t length, uint8_t out[32]) {
  BCRYPT_HASH_HANDLE h = NULL;
  if (BCryptCreateHash(BCRYPT_SHA256_ALG_HANDLE, &h, NULL, 0, NULL, 0, 0)) return 0;
  int ok = 1;
  const uint8_t *p = data;
  while (ok && length) {
    ULONG n = length > 0x40000000 ? 0x40000000 : (ULONG)length;
    ok = !BCryptHashData(h, (PUCHAR)p, n, 0);
    p += n; length -= n;
  }
  ok = ok && !BCryptFinishHash(h, out, 32, 0);
  BCryptDestroyHash(h);
  return ok;
}
int cw_random(void *out, size_t length) { return !BCryptGenRandom(NULL, out, (ULONG)length, BCRYPT_USE_SYSTEM_PREFERRED_RNG); }

// MARK: Files

int cw_kind(const uint16_t *path) {
  WIN32_FIND_DATAW f;
  DWORD a = GetFileAttributesW((LPCWSTR)path);
  if (a == INVALID_FILE_ATTRIBUTES) {
    DWORD e = GetLastError();
    return e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND || e == ERROR_INVALID_NAME || e == ERROR_BAD_NETPATH || e == ERROR_NOT_READY ? 0 : -1;
  }
  if (a & FILE_ATTRIBUTE_REPARSE_POINT) {
    HANDLE h = FindFirstFileW((LPCWSTR)path, &f);
    if (h == INVALID_HANDLE_VALUE) return -1;
    FindClose(h);
    if (f.dwReserved0 == IO_REPARSE_TAG_SYMLINK || f.dwReserved0 == IO_REPARSE_TAG_MOUNT_POINT) return 3;
    if (f.dwReserved0 == IO_REPARSE_TAG_AF_UNIX) return 4;
  }
  return a & FILE_ATTRIBUTE_DIRECTORY ? 2 : a & FILE_ATTRIBUTE_DEVICE ? 4 : 1;
}
int cw_replace(const uint16_t *from, const uint16_t *to) {
  // Virus scanners and backup tools hold a fresh file open for a moment, so a refusal is tried again for a second.
  for (int i = 0; ; i++) {
    if (MoveFileExW((LPCWSTR)from, (LPCWSTR)to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return 1;
    DWORD e = GetLastError();
    if (i >= 20 || (e != ERROR_ACCESS_DENIED && e != ERROR_SHARING_VIOLATION)) return 0;
    Sleep(50);
  }
}
int cw_free_name(const uint16_t *path) { return DeleteFileW((LPCWSTR)path) || GetLastError() == ERROR_FILE_NOT_FOUND; }
uint64_t cw_process_started(uint32_t pid) {
  HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid);
  if (!h) return 0;
  FILETIME made, ended, k, u;
  uint64_t t = 0;
  if (WaitForSingleObject(h, 0) == WAIT_TIMEOUT && GetProcessTimes(h, &made, &ended, &k, &u)) t = (uint64_t)made.dwHighDateTime << 32 | made.dwLowDateTime;
  CloseHandle(h);
  return t;
}

// MARK: Secrets

int32_t cw_secret_read(const uint16_t *target, uint8_t *out, int32_t room) {
  PCREDENTIALW c;
  if (!CredReadW((LPCWSTR)target, CRED_TYPE_GENERIC, 0, &c)) return GetLastError() == ERROR_NOT_FOUND ? -1 : -2;
  int32_t n = (int32_t)c->CredentialBlobSize;
  if (n <= room) memcpy(out, c->CredentialBlob, n); else n = -2;
  CredFree(c);
  return n;
}
int cw_secret_write(const uint16_t *target, const uint16_t *user, const uint8_t *data, int32_t length) {
  CREDENTIALW c = {0};
  c.Type = CRED_TYPE_GENERIC; c.Persist = CRED_PERSIST_LOCAL_MACHINE;
  c.TargetName = (LPWSTR)target; c.UserName = (LPWSTR)user; c.CredentialBlob = (LPBYTE)data; c.CredentialBlobSize = length;
  return CredWriteW(&c, 0);
}
int cw_secret_delete(const uint16_t *target) { return CredDeleteW((LPCWSTR)target, CRED_TYPE_GENERIC, 0) || GetLastError() == ERROR_NOT_FOUND; }

// MARK: Commands

static BOOL pipe_pair(HANDLE *inner, HANDLE *outer, BOOL childReads) {
  SECURITY_ATTRIBUTES s = {sizeof s, NULL, TRUE};
  HANDLE r, w;
  if (!CreatePipe(&r, &w, &s, 1 << 16)) return FALSE;
  *inner = childReads ? r : w; *outer = childReads ? w : r;
  return SetHandleInformation(*outer, HANDLE_FLAG_INHERIT, 0);
}
static void drop(HANDLE h) { if (h) CloseHandle(h); }

uint32_t cw_start(const uint16_t *exe, uint16_t *line, const uint16_t *environment, const uint16_t *folder, cw_command *out) {
  HANDLE ci = NULL, co = NULL, ce = NULL, i = NULL, o = NULL, e = NULL, job = NULL;
  DWORD error = 0;
  STARTUPINFOEXW s = {0};
  PROCESS_INFORMATION p = {0};
  SIZE_T size = 0;
  if (!pipe_pair(&ci, &i, TRUE) || !pipe_pair(&co, &o, FALSE) || !pipe_pair(&ce, &e, FALSE)) goto failed;
  job = CreateJobObjectW(NULL, NULL);
  if (!job) goto failed;
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limit = {0};
  limit.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limit, sizeof limit);
  // Only these three pipes are passed on: another command starting at the same moment must not keep them open.
  HANDLE pass[3] = {ci, co, ce};
  InitializeProcThreadAttributeList(NULL, 1, 0, &size);
  s.lpAttributeList = malloc(size);
  if (!s.lpAttributeList || !InitializeProcThreadAttributeList(s.lpAttributeList, 1, 0, &size)) goto failed;
  UpdateProcThreadAttribute(s.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, pass, sizeof pass, NULL, NULL);
  s.StartupInfo.cb = sizeof s; s.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
  s.StartupInfo.hStdInput = ci; s.StartupInfo.hStdOutput = co; s.StartupInfo.hStdError = ce;
  if (!CreateProcessW((LPCWSTR)exe, (LPWSTR)line, NULL, NULL, TRUE, CREATE_NO_WINDOW | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT | EXTENDED_STARTUPINFO_PRESENT,
                      (LPVOID)environment, (LPCWSTR)folder, &s.StartupInfo, &p)) goto failed;
  AssignProcessToJobObject(job, p.hProcess);
  ResumeThread(p.hThread); CloseHandle(p.hThread);
  goto done;
failed:
  error = GetLastError(); if (!error) error = ERROR_NOT_ENOUGH_MEMORY;
  drop(i); drop(o); drop(e); drop(job);
done:
  if (s.lpAttributeList) free(s.lpAttributeList);
  drop(ci); drop(co); drop(ce);
  if (!error) { out->process = p.hProcess; out->job = job; out->in = (intptr_t)i; out->out = (intptr_t)o; out->err = (intptr_t)e; out->pid = p.dwProcessId; }
  return error;
}
int32_t cw_pipe_read(intptr_t pipe, void *out, int32_t room) { DWORD n = 0; return ReadFile((HANDLE)pipe, out, room, &n, NULL) ? (int32_t)n : 0; }
int32_t cw_pipe_write(intptr_t pipe, const void *data, int32_t length) { DWORD n = 0; return WriteFile((HANDLE)pipe, data, length, &n, NULL) ? (int32_t)n : -1; }
void cw_pipe_close(intptr_t pipe) { CloseHandle((HANDLE)pipe); }
uint32_t cw_wait(cw_command *c, uint32_t ms, uint32_t *status) {
  DWORD r = WaitForSingleObject(c->process, ms), code = 0;
  if (r == WAIT_OBJECT_0 && status && GetExitCodeProcess(c->process, &code)) *status = code;
  return r;
}
void cw_kill(cw_command *c) { TerminateJobObject(c->job, 1); }
void cw_release(cw_command *c) { drop(c->process); drop(c->job); }
int32_t cw_search_path(const uint16_t *name, uint16_t *out, int32_t room) { DWORD n = SearchPathW(NULL, (LPCWSTR)name, NULL, room, (LPWSTR)out, NULL); return n < (DWORD)room ? (int32_t)n : 0; }

// MARK: Sockets

static void wsa(void) { static LONG once; if (!InterlockedExchange(&once, 1)) { WSADATA d; WSAStartup(MAKEWORD(2, 2), &d); } }
int cw_error(void) { return WSAGetLastError(); }
static int local(const char *path, struct sockaddr_un *a) {
  memset(a, 0, sizeof *a); a->sun_family = AF_UNIX;
  if (strlen(path) >= sizeof a->sun_path) { WSASetLastError(WSAENAMETOOLONG); return 0; }
  strcpy(a->sun_path, path);
  return 1;
}
static int32_t fresh(int family) { wsa(); SOCKET s = WSASocketW(family, SOCK_STREAM, 0, NULL, 0, WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT); return s == INVALID_SOCKET ? -1 : (int32_t)s; }
static int32_t fail(int32_t s) { int e = WSAGetLastError(); if (s >= 0) closesocket((SOCKET)s); WSASetLastError(e); return -1; }

int32_t cw_connect_local(const char *path) {
  struct sockaddr_un a; int32_t s = fresh(AF_UNIX);
  if (s < 0 || !local(path, &a) || connect((SOCKET)s, (struct sockaddr *)&a, sizeof a)) return fail(s);
  return s;
}
int32_t cw_listen_local(const char *path, int backlog) {
  struct sockaddr_un a; int32_t s = fresh(AF_UNIX);
  if (s < 0 || !local(path, &a) || bind((SOCKET)s, (struct sockaddr *)&a, sizeof a) || listen((SOCKET)s, backlog)) return fail(s);
  return s;
}
int32_t cw_listen_loopback(uint16_t *port) {
  struct sockaddr_in a = {0}; int size = sizeof a; int32_t s = fresh(AF_INET);
  a.sin_family = AF_INET; a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (s < 0 || bind((SOCKET)s, (struct sockaddr *)&a, sizeof a) || listen((SOCKET)s, 8) || getsockname((SOCKET)s, (struct sockaddr *)&a, &size)) return fail(s);
  *port = ntohs(a.sin_port);
  return s;
}
int32_t cw_accept(int32_t s, int32_t ms) {
  WSAPOLLFD p = {(SOCKET)s, POLLRDNORM, 0};
  int n = WSAPoll(&p, 1, ms);
  if (n == 0) return -2;
  if (n < 0) return -1;
  SOCKET c = accept((SOCKET)s, NULL, NULL);
  if (c == INVALID_SOCKET) return -1;
  SetHandleInformation((HANDLE)c, HANDLE_FLAG_INHERIT, 0);
  return (int32_t)c;
}
int cw_gone(int32_t s) {
  WSAPOLLFD p = {(SOCKET)s, POLLWRNORM, 0};
  if (WSAPoll(&p, 1, 0) <= 0 || !(p.revents & (POLLHUP | POLLERR | POLLNVAL))) return 0;
  // Windows says "hung up" as soon as the other side has finished sending, though it may still be listening. Sending nothing tells the two apart.
  char none = 0;
  return send((SOCKET)s, &none, 0, 0) == SOCKET_ERROR;
}
int32_t cw_read(int32_t fd, void *out, int32_t room) {
  wsa();
  int n = recv((SOCKET)fd, out, room, 0);
  return n == SOCKET_ERROR && WSAGetLastError() == WSAENOTSOCK ? _read(fd, out, room) : n;
}
int32_t cw_write(int32_t fd, const void *data, int32_t length) {
  wsa();
  int n = send((SOCKET)fd, data, length, 0);
  return n == SOCKET_ERROR && WSAGetLastError() == WSAENOTSOCK ? _write(fd, data, length) : n;
}
void cw_shutdown(int32_t s) { shutdown((SOCKET)s, SD_BOTH); }
void cw_shutdown_write(int32_t s) { shutdown((SOCKET)s, SD_SEND); }
void cw_close(int32_t s) { closesocket((SOCKET)s); }
void cw_timeout(int32_t s, int reading, int seconds) { DWORD ms = seconds * 1000; setsockopt((SOCKET)s, SOL_SOCKET, reading ? SO_RCVTIMEO : SO_SNDTIMEO, (const char *)&ms, sizeof ms); }
intptr_t cw_lock_file(const uint16_t *path) {
  HANDLE h = CreateFileW((LPCWSTR)path, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_DELETE_ON_CLOSE, NULL);
  return h == INVALID_HANDLE_VALUE ? -1 : (intptr_t)h;
}
void cw_unlock_file(intptr_t h) { CloseHandle((HANDLE)h); }
void cw_binary_stdio(void) { _setmode(0, _O_BINARY); _setmode(1, _O_BINARY); }
int cw_open_app(const uint16_t *exe, const uint16_t *arguments) {
  STARTUPINFOW s = {sizeof s}; PROCESS_INFORMATION p;
  s.dwFlags = STARTF_USESHOWWINDOW; s.wShowWindow = SW_SHOWNOACTIVATE;       // never takes the keyboard from whatever the person is doing
  wchar_t line[2048];
  if (wcslen((LPCWSTR)exe) + wcslen((LPCWSTR)arguments) > 2000) return 0;
  wcscpy(line, L"\""); wcscat(line, (LPCWSTR)exe); wcscat(line, L"\" "); wcscat(line, (LPCWSTR)arguments);
  if (!CreateProcessW((LPCWSTR)exe, line, NULL, NULL, FALSE, 0, NULL, NULL, &s, &p)) return 0;
  CloseHandle(p.hThread); CloseHandle(p.hProcess);
  return 1;
}

// MARK: The main queue

// The hooks Foundation's own run loop uses.
__declspec(dllimport) HANDLE _dispatch_get_main_queue_handle_4CF(void);
__declspec(dllimport) void _dispatch_main_queue_callback_4CF(void *);
void cw_run_main_queue(void) {
  HANDLE h = _dispatch_get_main_queue_handle_4CF();
  for (;;) { WaitForSingleObject(h, INFINITE); _dispatch_main_queue_callback_4CF(NULL); }
}
#else
typedef int cw_nothing;
#endif
