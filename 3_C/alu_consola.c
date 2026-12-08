/*
 * alu_consola.c - Consola por UART para operar el IP alu_ip (ALU de 32 bits, AXI4-Lite).
 *
 * Se escribe una operación en la terminal serie (minicom, 115200 8N1) y el programa la
 * ejecuta en el IP, muestra RESULT y FLAGS y los compara con el modelo en C.
 *
 *   alu> MUL 1234 5678
 *   MUL 00001234, 00005678 -> 06260060 [----]   (dec 103153760)   ref: OK
 *
 * Formato: OPERACION A B   (A y B en hexadecimal, con o sin 0x; NOT usa solo A)
 * Operaciones: ADD SUB MUL AND OR XOR NOT SLL SRL SRA ROL ROR
 * Otros comandos: HELP (o ?), REGS (lee los registros del IP)
 *
 * Mapa de registros (offsets desde la base del IP):
 *   0x00 A (R/W)  0x04 B (R/W)  0x08 OP (R/W, bits 3..0)
 *   0x0C RESULT (R)  0x10 FLAGS (R: bit0 Z, bit1 N, bit2 C, bit3 V)
 */
#include <stdint.h>
#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"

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

static const char *op_nombre[N_OPS] = {
    "ADD", "SUB", "MUL", "AND", "OR", "XOR", "NOT",
    "SLL", "SRL", "SRA", "ROL", "ROR"
};

/* ---------- Modelo de referencia (igual que en alu_test.c) ---------- */
static void alu_ref(uint32_t a, uint32_t b, uint32_t op, uint32_t *y, uint32_t *flags)
{
    uint32_t r = 0, c = 0, v = 0;
    uint32_t n = b & 31u;
    uint64_t s;
    int64_t  ps;

    switch (op) {
    case OP_ADD:
        s = (uint64_t)a + b;
        r = (uint32_t)s;
        c = (uint32_t)(s >> 32);
        v = ((~(a ^ b)) & (a ^ r)) >> 31;
        break;
    case OP_SUB:
        r = a - b;
        c = (a >= b);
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
    case OP_SRA: r = (uint32_t)((int32_t)a >> n); break;
    case OP_ROL: r = (a << n) | (a >> ((32u - n) & 31u)); break;
    case OP_ROR: r = (a >> n) | (a << ((32u - n) & 31u)); break;
    default:     r = 0; break;
    }
    *y = r;
    *flags = (r == 0 ? FLAG_Z : 0) | ((r >> 31) ? FLAG_N : 0) |
             (c ? FLAG_C : 0) | (v ? FLAG_V : 0);
}

/* ---------- Acceso al IP ---------- */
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

/* ---------- Lectura de una linea por UART ---------- */
#define LARGO_LINEA 64

/* ECO = 1: el programa devuelve cada tecla (minicom sin eco local).
 * ECO = 0: no devuelve nada; para ver lo que se escribe, activar el eco local de minicom
 *          (Ctrl-A E). */
#define ECO 0

static int leer_linea(char *buf, int max)
{
    int n = 0;
    char c;

    for (;;) {
        c = inbyte();
        if (c == '\r' || c == '\n') {
            xil_printf("\r\n");
            buf[n] = '\0';
            return n;
        }
        if (c == 0x08 || c == 0x7F) {           /* backspace / delete */
            if (n > 0) {
                n--;
                if (ECO)
                    xil_printf("\b \b");
            }
            continue;
        }
        if (c >= ' ' && c <= '~' && n < max - 1) {
            buf[n++] = c;
            if (ECO)
                outbyte(c);
        }
    }
}

/* ---------- Analisis de la linea ---------- */
static char mayuscula(char c)
{
    return (c >= 'a' && c <= 'z') ? (char)(c - 'a' + 'A') : c;
}

/* Separa la linea en palabras (en el lugar). Devuelve la cantidad. */
static int separar(char *s, char *pal[], int max)
{
    int n = 0;
    while (*s && n < max) {
        while (*s == ' ' || *s == '\t' || *s == ',')
            *s++ = '\0';
        if (!*s)
            break;
        pal[n++] = s;
        while (*s && *s != ' ' && *s != '\t' && *s != ',')
            s++;
    }
    return n;
}

static int igual(const char *a, const char *b)       /* sin distinguir mayusculas */
{
    while (*a && *b) {
        if (mayuscula(*a) != mayuscula(*b))
            return 0;
        a++;
        b++;
    }
    return *a == *b;
}

/* Hexadecimal de hasta 8 digitos, con 0x opcional. Devuelve 1 si es valido. */
static int leer_hex(const char *s, uint32_t *v)
{
    uint32_t r = 0;
    int dig = 0;
    char c;

    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
        s += 2;
    while ((c = mayuscula(*s++)) != '\0') {
        if (c >= '0' && c <= '9')      r = (r << 4) | (uint32_t)(c - '0');
        else if (c >= 'A' && c <= 'F') r = (r << 4) | (uint32_t)(c - 'A' + 10);
        else                           return 0;
        if (++dig > 8)
            return 0;
    }
    if (dig == 0)
        return 0;
    *v = r;
    return 1;
}

static void ayuda(void)
{
    xil_printf("Formato: OPERACION A B   (A y B en hexadecimal; NOT usa solo A)\r\n");
    xil_printf("  ADD SUB MUL AND OR XOR NOT SLL SRL SRA ROL ROR\r\n");
    xil_printf("  En desplazamientos y rotaciones solo cuentan los 5 bits bajos de B.\r\n");
    xil_printf("Ejemplos:  ADD 7FFFFFFF 1    MUL 1234 5678    ROR 12345678 8\r\n");
    xil_printf("Otros: HELP (o ?) muestra esta ayuda, REGS lee los registros del IP.\r\n");
    xil_printf("Flags: [VCNZ]  V desborde, C acarreo, N negativo, Z cero.\r\n");
}

static void mostrar_regs(void)
{
    char fs[5];
    uint32_t f = Xil_In32(ALU_BASE + ALU_REG_FLAGS);

    flags_str(f, fs);
    xil_printf("A=%08x  B=%08x  OP=%08x  RESULT=%08x  FLAGS=%08x [%s]\r\n",
               Xil_In32(ALU_BASE + ALU_REG_A), Xil_In32(ALU_BASE + ALU_REG_B),
               Xil_In32(ALU_BASE + ALU_REG_OP), Xil_In32(ALU_BASE + ALU_REG_RESULT), f, fs);
}

static void ejecutar(int op, uint32_t a, uint32_t b)
{
    uint32_t y_hw, f_hw, y_ref, f_ref;
    char fs_hw[5], fs_ref[5];

    alu_hw(a, b, (uint32_t)op, &y_hw, &f_hw);
    alu_ref(a, b, (uint32_t)op, &y_ref, &f_ref);
    flags_str(f_hw, fs_hw);

    xil_printf("%s %08x, %08x -> %08x [%s]   (dec %d)   ref: ",
               op_nombre[op], a, b, y_hw, fs_hw, (int)(int32_t)y_hw);
    if (y_hw == y_ref && f_hw == f_ref) {
        xil_printf("OK\r\n");
    } else {
        flags_str(f_ref, fs_ref);
        xil_printf("DIFIERE (esperado %08x [%s])\r\n", y_ref, fs_ref);
    }
}

int main(void)
{
    char linea[LARGO_LINEA];
    char *pal[4];
    int n, op;
    uint32_t a, b;

    xil_printf("\r\n==== Consola del IP alu_ip (base 0x%08x) ====\r\n", ALU_BASE);
    ayuda();

    for (;;) {
        xil_printf("alu> ");
        leer_linea(linea, LARGO_LINEA);
        n = separar(linea, pal, 4);
        if (n == 0)
            continue;

        if (igual(pal[0], "HELP") || igual(pal[0], "?")) {
            ayuda();
            continue;
        }
        if (igual(pal[0], "REGS")) {
            mostrar_regs();
            continue;
        }

        for (op = 0; op < N_OPS; op++)
            if (igual(pal[0], op_nombre[op]))
                break;
        if (op == N_OPS) {
            xil_printf("Operacion desconocida: %s  (HELP para ver la lista)\r\n", pal[0]);
            continue;
        }

        b = 0;
        if (n < 2 || !leer_hex(pal[1], &a) ||
            (op != OP_NOT && (n < 3 || !leer_hex(pal[2], &b))) ||
            (op == OP_NOT && n >= 3 && !leer_hex(pal[2], &b))) {
            xil_printf("Operandos invalidos. Ej: %s 1234 %s\r\n", op_nombre[op],
                       op == OP_NOT ? "" : "5678");
            continue;
        }
        ejecutar(op, a, b);
    }
    return 0;
}
