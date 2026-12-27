#include <stdio.h>
#include <string.h>
#include <windows.h>

int main(int argc, char **argv)
{
    int i;
    char modulePath[MAX_PATH];
    char jsonPath[MAX_PATH];
    char *separator;
    FILE *in;
    char buffer[4096];
    size_t count;

    for (i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "-legacy") == 0) {
            fputs("[]\n", stdout);
            return 0;
        }
    }

    if (!GetModuleFileNameA(NULL, modulePath, MAX_PATH)) {
        return 1;
    }

    strcpy(jsonPath, modulePath);
    separator = strrchr(jsonPath, '\\');
    if (!separator) {
        separator = strrchr(jsonPath, '/');
    }
    if (!separator) {
        return 1;
    }
    strcpy(separator + 1, "vswhere.json");

    in = fopen(jsonPath, "rb");
    if (!in) {
        return 1;
    }
    while ((count = fread(buffer, 1, sizeof(buffer), in)) > 0) {
        fwrite(buffer, 1, count, stdout);
    }
    fclose(in);
    return 0;
}
