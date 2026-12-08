/*
 * alu_test.c - Prueba del IP alu_ip (ALU de 32 bits con AXI4-Lite) desde el Cortex-A9.
 *
 * Para cada caso escribe A, B y OP en el IP, lee RESULT y FLAGS, y los compara con el
 * resultado calculado en C (alu_ref). Imprime OK/FALLA por caso dirigido y un resumen
 * de los casos pseudoaleatorios.
 *
 * Mapa de registros (offsets desde la base del IP):
 *   0x00 A (R/W)  0x04 B (R/W)  0x08 OP (R/W, bits 3..0)
 *   0x0C RESULT (R)  0x10 FLAGS (R: bit0 Z, bit1 N, bit2 C, bit3 V)
 */
#include <stdint.h>
#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"

/* La instancia del IP en el block design tiene que llamarse alu_ip (ver la guia). */
#ifndef XPAR_ALU_IP_S_AXI_BASEADDR
#error "No existe XPAR_ALU_IP_S_AXI_BASEADDR: renombrar la instancia del IP a alu_ip y regenerar el BSP"
#endif

#define ALU_BASE        XPAR_ALU_IP_S_AXI_BASEADDR
#define ALU_REG_A       0x00
#define ALU_REG_B       0x04
#define ALU_REG_OP      0x08
#define ALU_REG_RESULT  0x0C
#define ALU_REG_FLAGS   0x10

#define FLAG_Z 0x1u
#define FLAG_N 0x2u
#define FLAG_C 0x4u
#define FLAG_V 0x8u

enum { OP_ADD, OP_SUB, OP_MUL, OP_AND, OP_OR, OP_XOR, OP_NOT,
       OP_SLL, OP_SRL, OP_SRA, OP_ROL, OP_ROR, N_OPS };

static const char *op_nombre[16] = {
    "ADD", "SUB", "MUL", "AND", "OR ", "XOR", "NOT", "SLL",
    "SRL", "SRA", "ROL", "ROR", "--C", "--D", "--E", "--F"
};

/* Modelo de referencia en C: mismo comportamiento que la ALU en VHDL. */
static void alu_ref(uint32_t a, uint32_t b, uint32_t op, uint32_t *y, uint32_t *flags)
{
    uint32_t r = 0, c = 0, v = 0;
    uint32_t n = b & 31u;                       /* solo los 5 bits bajos de B */
    uint64_t s;
    int64_t  ps;

    switch (op) {
    case OP_ADD:
        s = (uint64_t)a + b;
        r = (uint32_t)s;
        c = (uint32_t)(s >> 32);
        v = ((~(a ^ b)) & (a ^ r)) >> 31;       /* mismos signos en A y B, distinto en Y */
        break;
    case OP_SUB:
        r = a - b;
        c = (a >= b);                           /* C = NOT préstamo */
        v = ((a ^ b) & (a ^ r)) >> 31;
        break;
    case OP_MUL:
        s = (uint64_t)a * b;
        r = (uint32_t)s;
        c = (s >> 32) != 0;
        ps = (int64_t)(int32_t)a * (int32_t)b;
        v = (ps < INT32_MIN) || (ps > INT32_MAX);
        break;
    case OP_AND: r = a & b; break;
    case OP_OR:  r = a | b; break;
    case OP_XOR: r = a ^ b; break;
    case OP_NOT: r = ~a; break;
    case OP_SLL: r = a << n; break;
    case OP_SRL: r = a >> n; break;
    case OP_SRA: r = (uint32_t)((int32_t)a >> n); break;   /* GCC: desplazamiento aritmético */
    case OP_ROL: r = (a << n) | (a >> ((32u - n) & 31u)); break;
    case OP_ROR: r = (a >> n) | (a << ((32u - n) & 31u)); break;
    default:     r = 0; break;
    }
    *y = r;
    *flags = (r == 0 ? FLAG_Z : 0) | ((r >> 31) ? FLAG_N : 0) |
             (c ? FLAG_C : 0) | (v ? FLAG_V : 0);
}

/* Ejecuta una operacion en el IP. */
static void alu_hw(uint32_t a, uint32_t b, uint32_t op, uint32_t *y, uint32_t *flags)
{
    Xil_Out32(ALU_BASE + ALU_REG_A, a);
    Xil_Out32(ALU_BASE + ALU_REG_B, b);
    Xil_Out32(ALU_BASE + ALU_REG_OP, op);
    *y     = Xil_In32(ALU_BASE + ALU_REG_RESULT);
    *flags = Xil_In32(ALU_BASE + ALU_REG_FLAGS);
}

static void flags_str(uint32_t f, char *s)
{
    s[0] = (f & FLAG_V) ? 'V' : '-';
    s[1] = (f & FLAG_C) ? 'C' : '-';
    s[2] = (f & FLAG_N) ? 'N' : '-';
    s[3] = (f & FLAG_Z) ? 'Z' : '-';
    s[4] = '\0';
}

/* Compara hardware contra referencia. Devuelve 1 si coincide. */
static int probar(uint32_t a, uint32_t b, uint32_t op, int imprimir)
{
    uint32_t y_hw, f_hw, y_ref, f_ref;
    char fs_hw[5], fs_ref[5];
    int ok;

    alu_hw(a, b, op, &y_hw, &f_hw);
    alu_ref(a, b, op, &y_ref, &f_ref);
    ok = (y_hw == y_ref) && (f_hw == f_ref);

    if (imprimir || !ok) {
        flags_str(f_hw, fs_hw);
        flags_str(f_ref, fs_ref);
        xil_printf("%s %s %08x, %08x -> %08x [%s]",
                   ok ? "OK   " : "FALLA", op_nombre[op & 15], a, b, y_hw, fs_hw);
        if (!ok)
            xil_printf("  esperado %08x [%s]", y_ref, fs_ref);
        xil_printf("\r\n");
    }
    return ok;
}

/* Generador pseudoaleatorio xorshift32 (semilla fija: corridas reproducibles). */
static uint32_t rnd_estado = 2026u;
static uint32_t rnd(void)
{
    rnd_estado ^= rnd_estado << 13;
    rnd_estado ^= rnd_estado >> 17;
    rnd_estado ^= rnd_estado << 5;
    return rnd_estado;
}

typedef struct { uint32_t a, b, op; } caso_t;

static const caso_t dirigidos[] = {
    {0x00000005, 0x00000003, OP_ADD},
    {0x7FFFFFFF, 0x00000001, OP_ADD},   /* V, N */
    {0xFFFFFFFF, 0x00000001, OP_ADD},   /* C, Z */
    {0x00000003, 0x00000005, OP_SUB},   /* N, préstamo */
    {0x80000000, 0x00000001, OP_SUB},   /* V */
    {0x00001234, 0x00005678, OP_MUL},
    {0x00010000, 0x00010000, OP_MUL},   /* C, V, Z */
    {0xFFFFFFFF, 0xFFFFFFFF, OP_MUL},   /* (-1)*(-1): C sí, V no */
    {0xF0F0F0F0, 0x0FF00FF0, OP_AND},
    {0xF0F0F0F0, 0x0FF00FF0, OP_OR},
    {0xF0F0F0F0, 0x0FF00FF0, OP_XOR},
    {0x12345678, 0x00000000, OP_NOT},
    {0x00000001, 0x0000001F, OP_SLL},
    {0x12345678, 0x80000004, OP_SLL},   /* solo cuentan los 5 bits bajos de B */
    {0x80000000, 0x0000001F, OP_SRL},
    {0x80000000, 0x0000001F, OP_SRA},
    {0x12345678, 0x00000004, OP_ROL},
    {0x12345678, 0x00000008, OP_ROR},
};

#define N_DIRIGIDOS   (sizeof(dirigidos) / sizeof(dirigidos[0]))
#define N_ALEATORIOS  10000

int main(void)
{
    uint32_t i, ok_dir = 0, ok_rnd = 0, ok_rw = 1;

    xil_printf("\r\n==== Prueba del IP alu_ip (base 0x%08x) ====\r\n", ALU_BASE);

    /* 1) Acceso al IP: escritura y relectura de los operandos */
    Xil_Out32(ALU_BASE + ALU_REG_A, 0xCAFEBABE);
    Xil_Out32(ALU_BASE + ALU_REG_B, 0x0BADF00D);
    if (Xil_In32(ALU_BASE + ALU_REG_A) != 0xCAFEBABE ||
        Xil_In32(ALU_BASE + ALU_REG_B) != 0x0BADF00D)
        ok_rw = 0;
    xil_printf("Relectura de A y B: %s\r\n", ok_rw ? "OK" : "FALLA");

    /* 2) Casos dirigidos (uno o mas por operacion) */
    xil_printf("\r\n-- Casos dirigidos --\r\n");
    for (i = 0; i < N_DIRIGIDOS; i++)
        ok_dir += probar(dirigidos[i].a, dirigidos[i].b, dirigidos[i].op, 1);

    /* 3) Casos pseudoaleatorios en las 12 operaciones (solo se imprimen las fallas) */
    xil_printf("\r\n-- %d casos pseudoaleatorios --\r\n", N_ALEATORIOS);
    for (i = 0; i < N_ALEATORIOS; i++)
        ok_rnd += probar(rnd(), rnd(), rnd() % N_OPS, 0);

    xil_printf("\r\n==== Resumen ====\r\n");
    xil_printf("Relectura A, B : %s\r\n", ok_rw ? "OK" : "FALLA");
    xil_printf("Dirigidos      : %d/%d OK\r\n", ok_dir, (int)N_DIRIGIDOS);
    xil_printf("Aleatorios     : %d/%d OK\r\n", ok_rnd, N_ALEATORIOS);
    xil_printf("RESULTADO      : %s\r\n",
               (ok_rw && ok_dir == N_DIRIGIDOS && ok_rnd == N_ALEATORIOS) ? "TODO OK" : "HAY FALLAS");
    return 0;
}
