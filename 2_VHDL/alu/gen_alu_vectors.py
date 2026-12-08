"""Genera vectores de prueba para la ALU de 32 bits (modelo de referencia en Python).

Formato de cada línea (hexadecimal, separado por espacios):
    A B OP Y F
donde F = flags con bit0 Z, bit1 N, bit2 C, bit3 V (el mismo orden que el
registro FLAGS del IP).

Uso:  python gen_alu_vectors.py [salida] [n_aleatorios] [semilla]
"""
import random
import sys

W = 32
M = 1 << W
H = 1 << (W - 1)
MASK = M - 1


def s(x):
    """Interpretación con signo (complemento a 2)."""
    return x - M if x & H else x


def alu(a, b, op):
    n = b & (W - 1)          # solo los log2(W) bits bajos de B
    c = v = 0
    if op == 0:              # ADD
        r = a + b
        y, c = r & MASK, int(r >= M)
        v = int(not (-H <= s(a) + s(b) < H))
    elif op == 1:            # SUB
        y, c = (a - b) & MASK, int(a >= b)
        v = int(not (-H <= s(a) - s(b) < H))
    elif op == 2:            # MUL
        p = a * b
        y, c = p & MASK, int(p >= M)
        v = int(not (-H <= s(a) * s(b) < H))
    elif op == 3: y = a & b
    elif op == 4: y = a | b
    elif op == 5: y = a ^ b
    elif op == 6: y = ~a & MASK
    elif op == 7: y = (a << n) & MASK
    elif op == 8: y = a >> n
    elif op == 9: y = (s(a) >> n) & MASK          # >> de Python es aritmético
    elif op == 10: y = ((a << n) | (a >> (W - n))) & MASK
    elif op == 11: y = ((a >> n) | (a << (W - n))) & MASK
    else: y = 0
    z = int(y == 0)
    neg = int(y >= H)
    return y, z | (neg << 1) | (c << 2) | (v << 3)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "alu_vectors_w32.txt"
    n_rand = int(sys.argv[2]) if len(sys.argv) > 2 else 20000
    rng = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 2026)

    casos = []
    # 1) Casos "vitrina" al principio: son los que se ven en la captura de ondas.
    casos += [
        (0x00000005, 0x00000003, 0),   # ADD  5 + 3
        (0x7FFFFFFF, 0x00000001, 0),   # ADD  desborde con signo (V)
        (0xFFFFFFFF, 0x00000001, 0),   # ADD  acarreo y cero (C, Z)
        (0x00000003, 0x00000005, 1),   # SUB  3 - 5 = -2 (N, préstamo)
        (0x80000000, 0x00000001, 1),   # SUB  desborde con signo (V)
        (0x00001234, 0x00005678, 2),   # MUL  sin desborde
        (0x00010000, 0x00010000, 2),   # MUL  parte alta /= 0 (C, V)
        (0x12345678, 0x00000008, 11),  # ROR 8
        (0x12345678, 0x00000004, 10),  # ROL 4
        (0x80000000, 0x0000001F, 9),   # SRA 31
    ]
    # 2) Dirigidos: valores de borde contra valores de borde, todas las operaciones.
    bordes = [0x00000000, 0x00000001, 0x00000002, 0x0000001F, 0x00000020,
              0x00000021, 0x0000FFFF, 0x7FFFFFFF, 0x80000000, 0x80000001,
              0xFFFF0000, 0xFFFFFFFE, 0xFFFFFFFF, 0x12345678, 0xDEADBEEF]
    for op in range(16):
        for a in bordes:
            for b in bordes:
                casos.append((a, b, op))
    # 3) Aleatorios: mezcla de valores uniformes y de magnitud chica/grande.
    def valor():
        k = rng.random()
        if k < 0.6:
            return rng.getrandbits(32)
        if k < 0.8:
            return rng.getrandbits(rng.randint(1, 16))
        return (M - 1 - rng.getrandbits(rng.randint(1, 16))) & MASK
    for _ in range(n_rand):
        casos.append((valor(), valor(), rng.randrange(16)))

    with open(out, "w", newline="\n") as f:
        for a, b, op in casos:
            y, fl = alu(a, b, op)
            f.write(f"{a:08X} {b:08X} {op:01X} {y:08X} {fl:01X}\n")
    print(f"{len(casos)} vectores escritos en {out}")


if __name__ == "__main__":
    main()
