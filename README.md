# Trabajo Práctico Final de Microarquitecturas y Softcores

IP core de una ALU de 32 bits con interfaz AXI4-Lite en Zynq-7000.
Autor: Gustavo Campero.

Placa Digilent Arty Z7-10 (xc7z010clg400-1), Vivado / SDK 2018.1.

La ALU combinacional de 32 bits (12 operaciones, flags V C N Z) se empaquetó como IP con
una interfaz esclava AXI4-Lite, se integró con el procesador ARM Cortex-A9 del Zynq y se
opera desde aplicaciones en C.

## Contenido

| Carpeta | Entregable |
|---|---|
| `1_Documentos/` | Informe y presentacion en PDF |
| `2_VHDL/` | Código VHDL propio (sin archivos generados por las herramientas) |
| `3_C/` | Aplicaciones en C |

### 2_VHDL

| Carpeta | Contenido |
|---|---|
| `alu/` | `alu.vhd`: la ALU, usada por todas las versiones del IP. `alu_tb_vectores.vhd`: testbench que lee vectores generados por `gen_alu_vectors.py` (modelo de referencia en Python). |
| `ip_alu_directa/` | IP con la salida de la ALU conectada directo al multiplexor de lectura del bus. |
| `ip_registro_salida/` | IP con RESULT y FLAGS registrados (`result_reg`, `flags_reg`) antes del multiplexor de lectura. |
| `ip_vio/` | Igual que la anterior, más el puerto `FLAGS_O[3:0]` para observar los flags con un VIO. No se probó en la placa. |

Cada carpeta de IP tiene el top (`alu_ip_v1_0.vhd`), la interfaz AXI4-Lite
(`alu_ip_v1_0_S_AXI.vhd`) y su testbench (`alu_ip_tb.vhd`), que imita al procesador con
transacciones AXI.

Mapa de registros (offsets desde la base del IP, `0x43C0_0000`):

| Offset | Registro | Acceso |
|---|---|---|
| `0x00` | A | R/W |
| `0x04` | B | R/W |
| `0x08` | OP (bits 3..0) | R/W |
| `0x0C` | RESULT | R |
| `0x10` | FLAGS (bit0 Z, bit1 N, bit2 C, bit3 V) | R |

### 3_C

- `alu_test.c`: prueba automática. Relee A y B, ejecuta 18 casos dirigidos y 10 000
  pseudoaleatorios y compara cada resultado con un modelo en C.
- `alu_consola.c`: consola por UART (115200 8N1). Se escribe `OPERACION A B` en
  hexadecimal y muestra el resultado, los flags y la comparación con el modelo.

Las dos son aplicaciones *standalone* del SDK y necesitan que la instancia del IP en el
block design se llame `alu_ip` (usan `XPAR_ALU_IP_S_AXI_BASEADDR`).
