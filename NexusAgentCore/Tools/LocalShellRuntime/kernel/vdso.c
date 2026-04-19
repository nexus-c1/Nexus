#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "kernel/elf.h"
#include "kernel/vdso.h"

__asm__(".data\n"
        ".global vdso_data\n"
        "vdso_data:\n"
        ".incbin \"vdso/libvdso.so.elf\"\n"
        ".skip "str(VDSO_PAGES)" * (1 << 12) - (. - vdso_data)\n");

struct sect_header {
    uint32_t name;
    uint32_t type;
    dword_t flags;
    dword_t addr;
    dword_t offset;
    dword_t size;
    uint32_t link;
    uint32_t info;
    dword_t addralign;
    dword_t entsize;
};

#define SHT_STRTAB 3
#define SHT_DYNSYM 11

static int vdso_lookup_symbols(const char *name, char *strings, struct elf_sym *syms, int num_syms) {
    if (strings == NULL || syms == NULL || num_syms <= 0)
        return 0;
    for (int i = 0; i < num_syms; i++) {
        char *sym_name = strings + syms[i].name;
        if (strcmp(name, sym_name) == 0)
            return syms[i].value;
    }
    return 0;
}

int vdso_symbol(const char *name) {
    struct elf_header *header = (void *) vdso_data;
    struct prg_header *ph = (void *) ((char *) header + header->prghead_off);

    // find the PT_DYNAMIC section
    struct dyn_ent *dyn = NULL;
    for (int i = 0; i < header->phent_count; i++) {
        if (ph[i].type == PT_DYNAMIC) {
            dyn = (void *) ((char *) header + ph[i].offset);
            break;
        }
    }
    if (dyn == NULL)
        goto fail;

    // grab pointers to the symbols and the strings
    char *strings = NULL;
    struct elf_sym *syms = NULL;
    uint32_t *hash = NULL;
    for (; dyn->tag != DT_NULL; dyn++) {
        void *p = (char *) header + dyn->val;
        if (dyn->tag == DT_STRTAB)
            strings = p;
        else if (dyn->tag == DT_SYMTAB)
            syms = p;
        else if (dyn->tag == DT_HASH)
            hash = p;
    }
    if (strings != NULL && syms != NULL && hash != NULL) {
        // conveniently enough, the hashtable includes the number of symbols, which doesn't seeem to be anywhere else
        // https://flapenguin.me/2017/04/24/elf-lookup-dt-hash/
        int num_syms = hash[1];
        int value = vdso_lookup_symbols(name, strings, syms, num_syms);
        if (value != 0)
            return value;
        return 0; // symbol not found
    }

    // Fallback for valid ELF files that don't publish DT_HASH in the dynamic table.
    struct sect_header *sh = (void *) ((char *) header + header->secthead_off);
    if (header->shent_count == 0 || header->shent_size < sizeof(struct sect_header))
        goto fail;
    for (int i = 0; i < header->shent_count; i++) {
        if (sh[i].type != SHT_DYNSYM || sh[i].entsize < sizeof(struct elf_sym) || sh[i].link >= header->shent_count)
            continue;
        struct sect_header *strtab = &sh[sh[i].link];
        if (strtab->type != SHT_STRTAB)
            continue;
        strings = (char *) header + strtab->offset;
        syms = (struct elf_sym *) ((char *) header + sh[i].offset);
        int num_syms = sh[i].size / sh[i].entsize;
        int value = vdso_lookup_symbols(name, strings, syms, num_syms);
        if (value != 0)
            return value;
        break;
    }
    return 0; // symbol not found

fail:
    // It shouldn't be possible to actually end up with an invalid vsdo compiled in
    fflush(stdout);
    fprintf(stderr, "invalid vdso. this should never happen.\n");
    fflush(stderr);
    abort();
}
