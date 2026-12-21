/*
 * shm-emulado: System V shared memory em espaço de usuário, para o PostgreSQL rodar no udocker do Android.
 *
 * No Android a chamada shmget é barrada pelo seccomp e o proot fica parado nela. O PostgreSQL só usa um
 * segmento SysV minúsculo (o "interlock" do postmaster); a memória de verdade já vai por mmap.
 * Carregado com LD_PRELOAD, este arquivo responde shmget/shmat/shmdt/shmctl com mmap anônimo compartilhado,
 * que é herdado pelos processos filhos no fork (é assim que os backends do PostgreSQL enxergam o segmento).
 *
 * Compilar (Alpine/musl):  gcc -shared -fPIC -O2 -o libshm-emulado.so shm-emulado.c
 */
#define _GNU_SOURCE
#include <errno.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/mman.h>
#include <sys/shm.h>
#include <time.h>
#include <unistd.h>

#define MAXIMO 64

static struct {
    int usado;
    int removido;
    key_t chave;
    size_t tamanho;
    void *endereco;
    int anexos;
    int modo;
} seg[MAXIMO];

static int achar(int id) {
    int i = id - 1;
    if (i < 0 || i >= MAXIMO || !seg[i].usado) return -1;
    return i;
}

int shmget(key_t chave, size_t tamanho, int flags) {
    if (chave != IPC_PRIVATE) {
        for (int i = 0; i < MAXIMO; i++) {
            if (seg[i].usado && !seg[i].removido && seg[i].chave == chave) {
                if ((flags & IPC_CREAT) && (flags & IPC_EXCL)) { errno = EEXIST; return -1; }
                if (tamanho > seg[i].tamanho) { errno = EINVAL; return -1; }
                return i + 1;
            }
        }
    }
    if (!(flags & IPC_CREAT)) { errno = ENOENT; return -1; }
    for (int i = 0; i < MAXIMO; i++) {
        if (seg[i].usado) continue;
        void *p = mmap(NULL, tamanho ? tamanho : 1, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) { errno = ENOMEM; return -1; }
        seg[i].usado = 1;
        seg[i].removido = 0;
        seg[i].chave = chave;
        seg[i].tamanho = tamanho;
        seg[i].endereco = p;
        seg[i].anexos = 0;
        seg[i].modo = flags & 0777;
        return i + 1;
    }
    errno = ENOSPC;
    return -1;
}

void *shmat(int id, const void *endereco, int flags) {
    (void)flags;
    int i = achar(id);
    if (i < 0) { errno = EINVAL; return (void *)-1; }
    if (endereco && endereco != seg[i].endereco) { errno = EINVAL; return (void *)-1; }
    seg[i].anexos++;
    return seg[i].endereco;
}

int shmdt(const void *endereco) {
    for (int i = 0; i < MAXIMO; i++) {
        if (seg[i].usado && seg[i].endereco == endereco) {
            if (seg[i].anexos > 0) seg[i].anexos--;
            return 0;
        }
    }
    errno = EINVAL;
    return -1;
}

int shmctl(int id, int comando, struct shmid_ds *info) {
    int i = achar(id);
    if (i < 0) { errno = EINVAL; return -1; }
    switch (comando) {
    case IPC_RMID:
        seg[i].removido = 1;
        return 0;
    case IPC_STAT:
        if (!info) { errno = EFAULT; return -1; }
        memset(info, 0, sizeof(*info));
        info->shm_perm.__key = seg[i].chave;
        info->shm_perm.uid = info->shm_perm.cuid = getuid();
        info->shm_perm.gid = info->shm_perm.cgid = getgid();
        info->shm_perm.mode = seg[i].modo;
        info->shm_segsz = seg[i].tamanho;
        info->shm_nattch = seg[i].anexos;
        info->shm_cpid = info->shm_lpid = getpid();
        info->shm_ctime = time(NULL);
        return 0;
    case IPC_SET:
        return 0;
    default:
        errno = EINVAL;
        return -1;
    }
}
