#include <errno.h>
#include <stdio.h>

int main(int argc, char **argv) {
    if (argc != 4) return 2;
    const char *staged = argv[1], *output = argv[2], *previous = argv[3];
    if (renamex_np(staged, output, RENAME_EXCL) == 0) return 0;
    if (errno != EEXIST || renamex_np(staged, output, RENAME_SWAP) != 0) {
        perror("앱 교체 실패");
        return 1;
    }
    // 표준 위치에는 이미 새 앱이 있다. 여기서 멈추면 앞 앱은 준비 폴더에 남는다.
    if (renamex_np(staged, previous, RENAME_EXCL) != 0) {
        perror("앞 앱 보관 실패");
        fprintf(stderr, "앞 앱 위치: %s\n", staged);
        return 1;
    }
    return 0;
}
