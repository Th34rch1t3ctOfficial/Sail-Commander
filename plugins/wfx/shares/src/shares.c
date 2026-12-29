/*
   Sail Commander
   -------------------------------------------------------------------------
   File system plugin: shared folders of computers in the local network

   Computers are found by themselves. Folders which are shared for everybody
   are opened at once, a name and a password are asked only when the computer
   does not let a guest in. They are kept in memory until the program is
   closed, they are never written anywhere.

     /                      computers
     /computer              its shared folders
     /computer/folder/...   files

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
*/

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "smb2/smb2.h"
#include "smb2/libsmb2.h"
#include "smb2/libsmb2-raw.h"
#include "smb2/libsmb2-share-enum.h"
#include "wfxplugin.h"

#define EXPORT __attribute__((visibility("default")))
#define INVALID ((HANDLE)(intptr_t)-1)

#define SMB_PORT 445
#define TIMEOUT 6
#define MAX_HOSTS 64
#define MAX_POOL 8
#define MAX_LOGINS 16
#define NAME_SIZE 256

typedef struct {
	char name[NAME_SIZE];
	char address[INET_ADDRSTRLEN];
} Host;

typedef struct {
	char address[INET_ADDRSTRLEN];
	char share[NAME_SIZE];
	struct smb2_context *smb2;
	time_t used;
} Connection;

typedef struct {
	int count, index;
	WIN32_FIND_DATAA *items;
} List;

typedef struct {
	char host[NAME_SIZE];
	char domain[NAME_SIZE];
	char user[NAME_SIZE];
	char password[NAME_SIZE];
} Login;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
/* Only one question at once */
static pthread_mutex_t login_lock = PTHREAD_MUTEX_INITIALIZER;
static Login logins[MAX_LOGINS];
static int login_count;
static Host hosts[MAX_HOSTS];
static int host_count;
static Connection *pool[MAX_POOL];

static tProgressProc progress_proc;
static tRequestProc request_proc;
static int plugin_number;

/* ---------------------------------------------------------------- texts */

static int is_czech(void)
{
	const char *names[] = {"LC_ALL", "LC_MESSAGES", "LANG"};
	for (int i = 0; i < 3; i++) {
		const char *value = getenv(names[i]);
		if (value && *value) return strncmp(value, "cs", 2) == 0;
	}
	return 0;
}

static void message(const char *english, const char *czech, const char *name)
{
	char text[1024];
	snprintf(text, sizeof(text), is_czech() ? czech : english, name);
	if (request_proc)
		request_proc(plugin_number, RT_MsgOK, "Sail Commander", text, NULL, 0);
}

static void show_error(const char *name, int error)
{
	if (error == -EACCES || error == -EPERM || error == -ECONNREFUSED)
		message("You are not allowed to open %s.", "K otevření %s chybí oprávnění.", name);
	else if (error == -ENOENT)
		message("%s was not found.", "%s neexistuje.", name);
	else
		message("%s does not answer.", "%s neodpovídá.", name);
}

/* ------------------------------------------------------------ computers */

static int is_private(uint32_t ip)
{
	return (ip >> 24) == 10 || (ip >> 20) == 0xAC1 || (ip >> 16) == 0xC0A8;
}

/* Name of the computer by NetBIOS (Windows, Samba) */
static void ask_names(Host *list, int count)
{
	static const unsigned char query[50] = {
		0x5C, 0x01, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0x20,
		'C','K','A','A','A','A','A','A','A','A','A','A','A','A','A','A',
		'A','A','A','A','A','A','A','A','A','A','A','A','A','A','A','A',
		0, 0, 0x21, 0, 1};
	struct sockaddr_in to;
	struct pollfd pfd;
	int s = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
	int waiting = count;

	if (s < 0) return;
	memset(&to, 0, sizeof(to));
	to.sin_family = AF_INET;
	to.sin_port = htons(137);
	for (int i = 0; i < count; i++) {
		inet_pton(AF_INET, list[i].address, &to.sin_addr);
		sendto(s, query, sizeof(query), 0, (struct sockaddr *)&to, sizeof(to));
	}
	pfd.fd = s;
	pfd.events = POLLIN;
	while (waiting > 0 && poll(&pfd, 1, 500) > 0) {
		unsigned char data[1024];
		char address[INET_ADDRSTRLEN];
		struct sockaddr_in from;
		socklen_t size = sizeof(from);
		int length = recvfrom(s, data, sizeof(data), 0, (struct sockaddr *)&from, &size);

		waiting--;
		if (length < 57 || data[0] != 0x5C || data[1] != 0x01) continue;
		inet_ntop(AF_INET, &from.sin_addr, address, sizeof(address));
		for (int i = 0; i < data[56]; i++) {
			const unsigned char *item = data + 57 + i * 18;
			char name[16];
			int end = 15;

			if (item + 18 > data + length) break;
			/* The service of files, not a group */
			if (item[15] != 0x20 || (item[16] & 0x80)) continue;
			memcpy(name, item, 15);
			while (end > 0 && (name[end - 1] == ' ' || name[end - 1] == 0)) end--;
			name[end] = 0;
			if (end == 0 || strchr(name, '/')) continue;
			for (int j = 0; j < count; j++)
				if (strcmp(list[j].address, address) == 0) strcpy(list[j].name, name);
			break;
		}
	}
	close(s);
}

static void ask_router(Host *host)
{
	struct sockaddr_in a;
	char name[NI_MAXHOST];

	memset(&a, 0, sizeof(a));
	a.sin_family = AF_INET;
	inet_pton(AF_INET, host->address, &a.sin_addr);
	if (getnameinfo((struct sockaddr *)&a, sizeof(a), name, sizeof(name), NULL, 0, NI_NAMEREQD) == 0) {
		char *dot = strchr(name, '.');
		if (dot) *dot = 0;
		if (*name && !strchr(name, '/')) snprintf(host->name, NAME_SIZE, "%.200s", name);
	}
}

static int compare_hosts(const void *a, const void *b)
{
	return strcasecmp(((const Host *)a)->name, ((const Host *)b)->name);
}

/* Tries all the addresses of the local network at once */
static void find_hosts(void)
{
	struct ifaddrs *all = NULL, *item;
	struct pollfd *pfd = calloc(1024, sizeof(*pfd));
	uint32_t *address = calloc(1024, sizeof(*address));
	Host *found = calloc(MAX_HOSTS, sizeof(*found));
	uint32_t networks[4];
	struct timeval start, now;
	int count = 0, network_count = 0, found_count = 0, left;

	if (!pfd || !address || !found || getifaddrs(&all) != 0) goto end;
	for (item = all; item && network_count < 4; item = item->ifa_next) {
		uint32_t own, network;
		int known = 0;

		if (!item->ifa_addr || item->ifa_addr->sa_family != AF_INET || !(item->ifa_flags & IFF_UP) ||
		    (item->ifa_flags & (IFF_LOOPBACK | IFF_POINTOPOINT))) continue;
		/* Not over mobile data */
		if (strncmp(item->ifa_name, "rmnet", 5) == 0 || strncmp(item->ifa_name, "ccmni", 5) == 0) continue;
		own = ntohl(((struct sockaddr_in *)item->ifa_addr)->sin_addr.s_addr);
		if (!is_private(own)) continue;
		network = own & 0xFFFFFF00;
		for (int i = 0; i < network_count; i++) known |= networks[i] == network;
		if (known) continue;
		networks[network_count++] = network;
		for (uint32_t i = 1; i < 255 && count < 1024; i++) {
			struct sockaddr_in a;
			int s;

			if (network + i == own) continue;
			s = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
			if (s < 0) break;
			memset(&a, 0, sizeof(a));
			a.sin_family = AF_INET;
			a.sin_port = htons(SMB_PORT);
			a.sin_addr.s_addr = htonl(network + i);
			if (connect(s, (struct sockaddr *)&a, sizeof(a)) != 0 && errno != EINPROGRESS) {
				close(s);
				continue;
			}
			pfd[count].fd = s;
			pfd[count].events = POLLOUT;
			address[count++] = network + i;
		}
	}
	freeifaddrs(all);

	left = count;
	gettimeofday(&start, NULL);
	while (left > 0) {
		int wait;

		gettimeofday(&now, NULL);
		wait = 1200 - (int)((now.tv_sec - start.tv_sec) * 1000 + (now.tv_usec - start.tv_usec) / 1000);
		if (wait <= 0 || poll(pfd, count, wait) <= 0) break;
		for (int i = 0; i < count; i++) {
			int error = 0;
			socklen_t size = sizeof(error);

			if (pfd[i].fd < 0 || !pfd[i].revents) continue;
			getsockopt(pfd[i].fd, SOL_SOCKET, SO_ERROR, &error, &size);
			if (error == 0 && found_count < MAX_HOSTS) {
				struct in_addr a = {htonl(address[i])};
				inet_ntop(AF_INET, &a, found[found_count].address, INET_ADDRSTRLEN);
				found_count++;
			}
			close(pfd[i].fd);
			pfd[i].fd = -1;
			left--;
		}
	}
	for (int i = 0; i < count; i++)
		if (pfd[i].fd >= 0) close(pfd[i].fd);

	ask_names(found, found_count);
	for (int i = 0; i < found_count; i++) {
		if (!found[i].name[0]) ask_router(&found[i]);
		if (!found[i].name[0]) strcpy(found[i].name, found[i].address);
		/* Two computers with the same name */
		for (int j = 0; j < i; j++)
			if (strcasecmp(found[i].name, found[j].name) == 0) strcpy(found[i].name, found[i].address);
	}
	qsort(found, found_count, sizeof(*found), compare_hosts);

	pthread_mutex_lock(&lock);
	memcpy(hosts, found, sizeof(*found) * found_count);
	host_count = found_count;
	pthread_mutex_unlock(&lock);
end:
	free(found);
	free(address);
	free(pfd);
}

static int host_address(const char *name, char *address)
{
	for (int turn = 0; turn < 2; turn++) {
		struct in_addr a;
		int found = 0;

		pthread_mutex_lock(&lock);
		for (int i = 0; i < host_count; i++)
			if (strcasecmp(hosts[i].name, name) == 0) {
				strcpy(address, hosts[i].address);
				found = 1;
			}
		pthread_mutex_unlock(&lock);
		if (found) return 1;
		if (inet_pton(AF_INET, name, &a) == 1) {
			snprintf(address, INET_ADDRSTRLEN, "%s", name);
			return 1;
		}
		/* A remembered folder after the start of the program */
		if (turn == 0) find_hosts();
	}
	return 0;
}

/* ---------------------------------------------------------- connections */

static void drop(Connection *c)
{
	if (!c) return;
	if (c->smb2) {
		smb2_disconnect_share(c->smb2);
		smb2_destroy_context(c->smb2);
	}
	free(c);
}

static void host_name(const char *address, char *name)
{
	snprintf(name, NAME_SIZE, "%s", address);
	for (int i = 0; i < host_count; i++)
		if (strcmp(hosts[i].address, address) == 0) snprintf(name, NAME_SIZE, "%s", hosts[i].name);
}

/* The password belongs to the name of the computer, the address can be given
   to another one later */
static int find_login(const char *address, Login *login)
{
	char name[NAME_SIZE];
	int found = 0;

	pthread_mutex_lock(&lock);
	host_name(address, name);
	for (int i = 0; i < login_count; i++)
		if (strcasecmp(logins[i].host, name) == 0) {
			if (login) *login = logins[i];
			found = 1;
		}
	pthread_mutex_unlock(&lock);
	return found;
}

static void forget_login(const char *address)
{
	char name[NAME_SIZE];

	pthread_mutex_lock(&lock);
	host_name(address, name);
	for (int i = 0; i < login_count; i++)
		if (strcasecmp(logins[i].host, name) == 0) {
			logins[i] = logins[--login_count];
			explicit_bzero(&logins[login_count], sizeof(Login));
			break;
		}
	pthread_mutex_unlock(&lock);
}

/* Asks for a name and a password, returns 0 when it was cancelled */
static int ask_login(const char *host, const char *address, int wrong)
{
	char text[1024], user[NAME_SIZE] = "";
	const char *format;
	char *slash;
	Login login;

	if (!request_proc) return 0;
	memset(&login, 0, sizeof(login));
	if (wrong && find_login(address, &login)) snprintf(user, sizeof(user), "%s", login.user);
	memset(&login, 0, sizeof(login));
	if (wrong)
		format = is_czech() ? "Jméno nebo heslo nesouhlasí. Jméno na počítači %s:" :
			"The name or the password is wrong. Your name at %s:";
	else
		format = is_czech() ? "Jméno na počítači %s:" : "Your name at %s:";
	snprintf(text, sizeof(text), format, host);
	if (!request_proc(plugin_number, RT_UserName, (char *)host, text, user, sizeof(user) - 1) || !*user) return 0;
	snprintf(text, sizeof(text), is_czech() ? "Heslo na počítači %s:" : "Your password at %s:", host);
	if (!request_proc(plugin_number, RT_Password, (char *)host, text, login.password, sizeof(login.password) - 1)) return 0;

	/* DOMAIN\user */
	slash = strchr(user, '\\');
	if (slash) {
		*slash = 0;
		strcpy(login.domain, user);
		strcpy(login.user, slash + 1);
	} else
		strcpy(login.user, user);

	forget_login(address);
	pthread_mutex_lock(&lock);
	host_name(address, login.host);
	if (login_count == MAX_LOGINS) memmove(logins, logins + 1, sizeof(Login) * --login_count);
	logins[login_count++] = login;
	/* Connections of the guest are not used anymore */
	for (int i = 0; i < MAX_POOL; i++)
		if (pool[i] && strcmp(pool[i]->address, address) == 0) {
			smb2_destroy_context(pool[i]->smb2);
			free(pool[i]);
			pool[i] = NULL;
		}
	pthread_mutex_unlock(&lock);
	explicit_bzero(&login, sizeof(login));
	return 1;
}

static int is_refused(int error)
{
	return error == -EACCES || error == -EPERM || error == -ECONNREFUSED;
}

static Connection *connect_share(const char *address, const char *share, int *error)
{
	Login login;
	int known = find_login(address, &login);

	/* A guest first, then nobody at all */
	for (int i = 0; i < 2; i++) {
		Connection *c = calloc(1, sizeof(*c));

		if (!c) return NULL;
		snprintf(c->address, sizeof(c->address), "%s", address);
		snprintf(c->share, sizeof(c->share), "%s", share);
		c->smb2 = smb2_init_context();
		if (!c->smb2) {
			free(c);
			*error = -ENOMEM;
			return NULL;
		}
		smb2_set_timeout(c->smb2, TIMEOUT);
		smb2_set_security_mode(c->smb2, SMB2_NEGOTIATE_SIGNING_ENABLED);
		if (known) {
			smb2_set_authentication(c->smb2, SMB2_SEC_NTLMSSP);
			smb2_set_user(c->smb2, login.user);
			smb2_set_password(c->smb2, login.password);
			if (*login.domain) smb2_set_domain(c->smb2, login.domain);
		} else if (i == 0) {
			smb2_set_authentication(c->smb2, SMB2_SEC_NTLMSSP);
			smb2_set_user(c->smb2, "guest");
			smb2_set_password(c->smb2, "");
		} else
			smb2_set_authentication(c->smb2, SMB2_SEC_NONE);
		*error = smb2_connect_share(c->smb2, address, share, known ? login.user : i == 0 ? "guest" : NULL);
		if (known) explicit_bzero(&login, sizeof(login));
		if (*error == 0) return c;
		smb2_destroy_context(c->smb2);
		free(c);
		if (known || *error == -ETIMEDOUT || *error == -EHOSTUNREACH) break;
	}
	return NULL;
}

/* Every operation has its own connection, so a list is shown during copying */
static Connection *take(const char *address, const char *share, int fresh, int *error)
{
	Connection *result = NULL;

	pthread_mutex_lock(&lock);
	for (int i = 0; i < MAX_POOL; i++) {
		Connection *c = pool[i];

		if (!c || strcmp(c->address, address) != 0 || strcasecmp(c->share, share) != 0) continue;
		pool[i] = NULL;
		if (!result && !fresh && time(NULL) - c->used < 60)
			result = c;
		else {
			/* Closed by the other side probably, no waiting for it */
			smb2_destroy_context(c->smb2);
			free(c);
		}
	}
	pthread_mutex_unlock(&lock);
	return result ? result : connect_share(address, share, error);
}

static void give(Connection *c)
{
	int oldest = 0;

	if (!c) return;
	c->used = time(NULL);
	pthread_mutex_lock(&lock);
	for (int i = 0; i < MAX_POOL; i++) {
		if (!pool[i]) {
			pool[i] = c;
			c = NULL;
			break;
		}
		if (pool[i]->used < pool[oldest]->used) oldest = i;
	}
	if (c) {
		Connection *old = pool[oldest];
		pool[oldest] = c;
		c = old;
	}
	pthread_mutex_unlock(&lock);
	drop(c);
}

/* Errors of a file, the connection itself works */
static int is_file_error(int error)
{
	return error == -ENOENT || error == -EACCES || error == -EEXIST || error == -ENOTEMPTY ||
	       error == -EISDIR || error == -ENOTDIR || error == -EPERM || error == -ENOSPC || error == -EBUSY ||
	       error == -EROFS;
}

/* Splits "/computer/share/folder/file" */
static int split(const char *path, char *host, char *share, char *rest, size_t size)
{
	const char *next;
	int parts = 0;

	*host = *share = *rest = 0;
	while (*path == '/') path++;
	if (!*path) return 0;
	next = strchrnul(path, '/');
	snprintf(host, NAME_SIZE, "%.*s", (int)(next - path), path);
	parts = 1;
	while (*next == '/') next++;
	if (*next) {
		path = next;
		next = strchrnul(path, '/');
		snprintf(share, NAME_SIZE, "%.*s", (int)(next - path), path);
		parts = 2;
		while (*next == '/') next++;
	}
	if (*next) {
		size_t length;
		snprintf(rest, size, "%s", next);
		length = strlen(rest);
		while (length > 0 && rest[length - 1] == '/') rest[--length] = 0;
		parts = 3;
	}
	return parts;
}

static Connection *open_path(const char *path, char *rest, size_t size, int *error)
{
	char host[NAME_SIZE], share[NAME_SIZE], address[INET_ADDRSTRLEN];

	*error = -ENOENT;
	if (split(path, host, share, rest, size) < 3) return NULL;
	if (!host_address(host, address)) {
		*error = -EHOSTUNREACH;
		return NULL;
	}
	return take(address, share, 0, error);
}

/* ----------------------------------------------------------------- list */

static WIN32_FIND_DATAA *add_item(List *list, const char *name, int folder)
{
	WIN32_FIND_DATAA *item;

	if (list->count % 64 == 0) {
		item = realloc(list->items, (list->count + 64) * sizeof(*item));
		if (!item) return NULL;
		list->items = item;
	}
	item = &list->items[list->count++];
	memset(item, 0, sizeof(*item));
	snprintf(item->cFileName, MAX_PATH, "%s", name);
	if (folder) item->dwFileAttributes = FILE_ATTRIBUTE_DIRECTORY;
	/* The time is not known */
	item->ftLastWriteTime.dwHighDateTime = 0xFFFFFFFF;
	item->ftLastWriteTime.dwLowDateTime = 0xFFFFFFFE;
	return item;
}

static void set_time(FILETIME *time, uint64_t seconds, uint64_t nsec)
{
	uint64_t value = seconds * 10000000ULL + nsec / 100 + 116444736000000000ULL;
	time->dwLowDateTime = (DWORD)value;
	time->dwHighDateTime = (DWORD)(value >> 32);
}

static int list_shares(const char *address, List *list)
{
	int error = 0;
	struct smb2_share_enum_reply *reply;
	Connection *c = connect_share(address, "IPC$", &error);

	if (!c) return error ? error : -EIO;
	reply = smb2_share_enum_sync(c->smb2, SMB2_SHARE_INFO_1);
	if (!reply) {
		error = -nterror_to_errno(smb2_get_nterror(c->smb2));
		smb2_destroy_context(c->smb2);
		free(c);
		return error ? error : -EIO;
	}
	for (uint32_t i = 0; i < reply->entries_read; i++) {
		const char *name = reply->share_info.info_1[i].netname;
		uint32_t type = reply->share_info.info_1[i].type;

		if ((type & 3) != SMB2_SHARE_TYPE_DISKTREE || (type & SMB2_SHARE_TYPE_HIDDEN)) continue;
		if (!name || !*name || name[strlen(name) - 1] == '$') continue;
		add_item(list, name, 1);
	}
	smb2_free_data(c->smb2, reply);
	drop(c);
	return 0;
}

static int list_files(const char *address, const char *share, const char *path, List *list, int *connected)
{
	int error = 0;

	for (int turn = 0; turn < 2; turn++) {
		struct smb2dirent *entry;
		struct smb2dir *dir;
		Connection *c = take(address, share, turn, &error);

		if (!c) return error ? error : -EIO;
		*connected = 1;
		dir = smb2_opendir(c->smb2, path);
		if (!dir) {
			error = -nterror_to_errno(smb2_get_nterror(c->smb2));
			if (is_file_error(error)) {
				give(c);
				return error;
			}
			/* The connection was closed meanwhile, once more */
			smb2_destroy_context(c->smb2);
			free(c);
			if (error == 0) error = -EIO;
			continue;
		}
		while ((entry = smb2_readdir(c->smb2, dir))) {
			WIN32_FIND_DATAA *item;

			if (strcmp(entry->name, ".") == 0 || strcmp(entry->name, "..") == 0 ||
			    strlen(entry->name) >= MAX_PATH) continue;
			item = add_item(list, entry->name, entry->st.smb2_type == SMB2_TYPE_DIRECTORY);
			if (!item) break;
			item->nFileSizeLow = (DWORD)entry->st.smb2_size;
			item->nFileSizeHigh = (DWORD)(entry->st.smb2_size >> 32);
			set_time(&item->ftLastWriteTime, entry->st.smb2_mtime, entry->st.smb2_mtime_nsec);
			set_time(&item->ftLastAccessTime, entry->st.smb2_atime, entry->st.smb2_atime_nsec);
			set_time(&item->ftCreationTime, entry->st.smb2_btime, entry->st.smb2_btime_nsec);
		}
		smb2_closedir(c->smb2, dir);
		give(c);
		return 0;
	}
	return error;
}

static int list_path(int parts, const char *address, const char *host, const char *share, const char *path, List *list)
{
	int error, connected = 0, asked = 0, before = find_login(address, NULL);

	for (int turn = 0; ; turn++) {
		connected = 0;
		error = parts == 1 ? list_shares(address, list) : list_files(address, share, path, list, &connected);
		if (!is_refused(error)) break;
		/* The name and the password are right, but not for this folder */
		if (connected && find_login(address, NULL)) break;
		if (turn == 5) break;

		pthread_mutex_lock(&login_lock);
		if (!before && !asked && find_login(address, NULL)) {
			/* The other panel has asked meanwhile */
			before = 1;
		} else {
			asked = ask_login(host, address, find_login(address, NULL));
			if (!asked) {
				/* Cancelled, nothing to say. A wrong password is not kept */
				forget_login(address);
				error = 0;
				list->count = 0;
				list->index = -1;
			}
		}
		pthread_mutex_unlock(&login_lock);
		if (list->index < 0) {
			list->index = 0;
			return 1;
		}
	}
	if (is_refused(error) && !connected) forget_login(address);
	return error;
}

EXPORT int DCPCALL FsInit(int number, tProgressProc progress, tLogProc log, tRequestProc request)
{
	(void)log;
	plugin_number = number;
	progress_proc = progress;
	request_proc = request;
	return 0;
}

EXPORT BOOL DCPCALL FsFindNext(HANDLE handle, WIN32_FIND_DATAA *data)
{
	List *list = handle;

	if (list->index >= list->count) return 0;
	*data = list->items[list->index++];
	return 1;
}

EXPORT int DCPCALL FsFindClose(HANDLE handle)
{
	List *list = handle;

	if (handle == INVALID || !list) return 0;
	free(list->items);
	free(list);
	return 0;
}

EXPORT HANDLE DCPCALL FsFindFirst(char *path, WIN32_FIND_DATAA *data)
{
	char host[NAME_SIZE], share[NAME_SIZE], rest[4096], address[INET_ADDRSTRLEN];
	List *list = calloc(1, sizeof(*list));
	int error = 0, parts;

	if (!list) return INVALID;
	parts = split(path, host, share, rest, sizeof(rest));
	if (parts == 0) {
		find_hosts();
		pthread_mutex_lock(&lock);
		for (int i = 0; i < host_count; i++) add_item(list, hosts[i].name, 1);
		pthread_mutex_unlock(&lock);
		/* That nothing was found is written in the empty list */
	} else if (!host_address(host, address)) {
		error = -EHOSTUNREACH;
	} else {
		error = list_path(parts, address, host, share, rest, list);
		if (error == 0 && parts == 1 && list->count == 0)
			message("%s does not share any folder.", "%s nesdílí žádnou složku.", host);
	}

	if (error < 0) show_error(parts == 1 || error == -EHOSTUNREACH ? host : share, error);
	if (!FsFindNext(list, data)) {
		FsFindClose(list);
		return INVALID;
	}
	return list;
}

/* ---------------------------------------------------------------- files */

static int report(char *from, char *to, uint64_t done, uint64_t size)
{
	int percent = size ? (int)(done * 100 / size) : 100;
	return progress_proc ? progress_proc(plugin_number, from, to, percent > 100 ? 100 : percent) : 0;
}

EXPORT int DCPCALL FsGetFile(char *remote, char *local, int flags, RemoteInfoStruct *info)
{
	char path[4096];
	int error, file, count = 0, result = FS_FILE_READERROR;
	uint32_t size;
	uint8_t *buffer = NULL;
	uint64_t done = 0;
	struct smb2fh *handle = NULL;
	struct smb2_stat_64 st;
	Connection *c;

	if (flags & FS_COPYFLAGS_RESUME) return FS_FILE_NOTSUPPORTED;
	c = open_path(remote, path, sizeof(path), &error);
	if (!c) return FS_FILE_READERROR;
	handle = smb2_open(c->smb2, path, O_RDONLY);
	if (!handle || smb2_fstat(c->smb2, handle, &st) != 0) {
		if (handle) smb2_close(c->smb2, handle);
		drop(c);
		return FS_FILE_NOTFOUND;
	}
	file = open(local, O_WRONLY | O_CREAT | O_CLOEXEC | (flags & FS_COPYFLAGS_OVERWRITE ? O_TRUNC : O_EXCL), 0644);
	if (file < 0) {
		result = errno == EEXIST ? FS_FILE_EXISTS : FS_FILE_WRITEERROR;
		goto end;
	}
	size = smb2_get_max_read_size(c->smb2);
	if (size > 1048576 || size == 0) size = 1048576;
	buffer = malloc(size);
	while (buffer && (count = smb2_read(c->smb2, handle, buffer, size)) > 0) {
		if (write(file, buffer, count) != count) {
			result = FS_FILE_WRITEERROR;
			goto end;
		}
		done += count;
		if (report(remote, local, done, st.smb2_size)) {
			result = FS_FILE_USERABORT;
			goto end;
		}
	}
	if (buffer && count == 0 && done >= st.smb2_size) {
		struct timespec times[2] = {{st.smb2_mtime, st.smb2_mtime_nsec}, {st.smb2_mtime, st.smb2_mtime_nsec}};
		futimens(file, times);
		result = FS_FILE_OK;
	}
end:
	free(buffer);
	if (file >= 0) {
		if (close(file) != 0 && result == FS_FILE_OK) result = FS_FILE_WRITEERROR;
		/* No half of a file is left */
		if (result != FS_FILE_OK) unlink(local);
	}
	smb2_close(c->smb2, handle);
	if (result == FS_FILE_READERROR) drop(c); else give(c);
	if (result == FS_FILE_OK && (flags & FS_COPYFLAGS_MOVE)) {
		c = open_path(remote, path, sizeof(path), &error);
		if (c) {
			if (smb2_unlink(c->smb2, path) != 0) result = FS_FILE_WRITEERROR;
			give(c);
		}
	}
	return result;
}

EXPORT int DCPCALL FsPutFile(char *local, char *remote, int flags)
{
	char path[4096];
	int error, file, count = 0, result = FS_FILE_WRITEERROR;
	uint32_t size;
	uint8_t *buffer = NULL;
	uint64_t done = 0;
	struct stat st;
	struct smb2_stat_64 remote_st;
	struct smb2fh *handle = NULL;
	Connection *c;

	if (flags & FS_COPYFLAGS_RESUME) return FS_FILE_NOTSUPPORTED;
	file = open(local, O_RDONLY | O_CLOEXEC);
	if (file < 0 || fstat(file, &st) != 0) {
		if (file >= 0) close(file);
		return FS_FILE_READERROR;
	}
	c = open_path(remote, path, sizeof(path), &error);
	if (!c) {
		close(file);
		return FS_FILE_WRITEERROR;
	}
	if (!(flags & FS_COPYFLAGS_OVERWRITE) && smb2_stat(c->smb2, path, &remote_st) == 0) {
		close(file);
		give(c);
		return FS_FILE_EXISTS;
	}
	handle = smb2_open(c->smb2, path, O_WRONLY | O_CREAT);
	if (!handle || smb2_ftruncate(c->smb2, handle, 0) != 0) {
		if (handle) smb2_close(c->smb2, handle);
		close(file);
		drop(c);
		return FS_FILE_WRITEERROR;
	}
	size = smb2_get_max_write_size(c->smb2);
	if (size > 1048576 || size == 0) size = 1048576;
	buffer = malloc(size);
	while (buffer && (count = read(file, buffer, size)) > 0) {
		int position = 0;

		while (position < count) {
			int written = smb2_write(c->smb2, handle, buffer + position, count - position);
			if (written <= 0) goto end;
			position += written;
		}
		done += count;
		if (report(local, remote, done, st.st_size)) {
			result = FS_FILE_USERABORT;
			goto end;
		}
	}
	if (count < 0) result = FS_FILE_READERROR;
	else if (buffer) result = FS_FILE_OK;
end:
	free(buffer);
	close(file);
	if (smb2_close(c->smb2, handle) != 0 && result == FS_FILE_OK) result = FS_FILE_WRITEERROR;
	if (result != FS_FILE_OK) smb2_unlink(c->smb2, path);
	if (result == FS_FILE_WRITEERROR) drop(c); else give(c);
	if (result == FS_FILE_OK && (flags & FS_COPYFLAGS_MOVE)) unlink(local);
	return result;
}

static int finish(Connection *c, int error)
{
	if (error == 0 || is_file_error(error)) give(c); else drop(c);
	return error == 0;
}

EXPORT BOOL DCPCALL FsDeleteFile(char *remote)
{
	char path[4096];
	int error;
	Connection *c = open_path(remote, path, sizeof(path), &error);
	return c && finish(c, smb2_unlink(c->smb2, path));
}

EXPORT BOOL DCPCALL FsMkDir(char *remote)
{
	char path[4096];
	int error;
	Connection *c = open_path(remote, path, sizeof(path), &error);
	return c && finish(c, smb2_mkdir(c->smb2, path));
}

EXPORT BOOL DCPCALL FsRemoveDir(char *remote)
{
	char path[4096];
	int error;
	Connection *c = open_path(remote, path, sizeof(path), &error);
	return c && finish(c, smb2_rmdir(c->smb2, path));
}

/* Moving inside one shared folder, copies go through the phone */
EXPORT int DCPCALL FsRenMovFile(char *from, char *to, BOOL move, BOOL overwrite, RemoteInfoStruct *info)
{
	char host[2][NAME_SIZE], share[2][NAME_SIZE], path[2][4096], address[INET_ADDRSTRLEN];
	struct smb2_stat_64 st;
	int error;
	Connection *c;

	(void)info;
	if (!move || split(from, host[0], share[0], path[0], 4096) < 3 || split(to, host[1], share[1], path[1], 4096) < 3 ||
	    strcasecmp(host[0], host[1]) != 0 || strcasecmp(share[0], share[1]) != 0) return FS_FILE_NOTSUPPORTED;
	if (!host_address(host[0], address)) return FS_FILE_READERROR;
	c = take(address, share[0], 0, &error);
	if (!c) return FS_FILE_READERROR;
	/* Only letters can be made bigger or smaller */
	if (strcasecmp(path[0], path[1]) != 0 && smb2_stat(c->smb2, path[1], &st) == 0) {
		if (!overwrite) {
			give(c);
			return FS_FILE_EXISTS;
		}
		smb2_unlink(c->smb2, path[1]);
	}
	return finish(c, smb2_rename(c->smb2, path[0], path[1])) ? FS_FILE_OK : FS_FILE_WRITEERROR;
}

EXPORT int DCPCALL FsGetBackgroundFlags(void)
{
	return BG_DOWNLOAD | BG_UPLOAD;
}

EXPORT void DCPCALL FsGetDefRootName(char *name, int size)
{
	snprintf(name, size, "SMB");
}
