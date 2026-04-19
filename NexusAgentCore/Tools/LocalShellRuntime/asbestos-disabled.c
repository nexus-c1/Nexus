#include "asbestos/asbestos.h"
#include "emu/cpu.h"
#include "emu/interrupt.h"

struct asbestos *asbestos_new(struct mmu *mmu) {
    (void) mmu;
    return NULL;
}

void asbestos_free(struct asbestos *asbestos) {
    (void) asbestos;
}

void asbestos_invalidate_range(struct asbestos *asbestos, page_t start, page_t end) {
    (void) asbestos;
    (void) start;
    (void) end;
}

void asbestos_invalidate_page(struct asbestos *asbestos, page_t page) {
    (void) asbestos;
    (void) page;
}

void asbestos_invalidate_all(struct asbestos *asbestos) {
    (void) asbestos;
}

int cpu_run_to_interrupt(struct cpu_state *cpu, struct tlb *tlb) {
    (void) cpu;
    (void) tlb;
    return INT_UNDEFINED;
}
