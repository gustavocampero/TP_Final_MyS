-- =============================================================================
-- Testbench de la ALU con W = 32 a partir de vectores generados en Python
-- (vectors/gen_alu_vectors.py): casos de vitrina, bordes x bordes en las 16
-- operaciones y casos aleatorios. Compara Y y los 4 flags.
-- Cada línea del archivo:  A B OP Y F   (hex; F = bit0 Z, bit1 N, bit2 C, bit3 V)
-- Al final imprime "ALU_TB_VEC W=32: <N> casos, <E> errores".
-- Las señales y_esp_s / flags_esp_s / error_s están para la captura de ondas.
-- =============================================================================
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use IEEE.std_logic_textio.all;
use STD.textio.all;

entity alu_tb_vectores is
    generic(VEC_FILE : string := "alu_vectors_w32.txt");
end entity;

architecture tb of alu_tb_vectores is
    constant W : integer := 32;

    signal A_s, B_s, Y_s : std_logic_vector(W-1 downto 0) := (others => '0');
    signal OP_s          : std_logic_vector(3 downto 0)   := (others => '0');
    signal Z_s, N_s, C_s, V_s : std_logic;

    signal flags_s     : std_logic_vector(3 downto 0);   -- V C N Z
    signal y_esp_s     : std_logic_vector(W-1 downto 0) := (others => '0');
    signal flags_esp_s : std_logic_vector(3 downto 0)   := (others => '0');
    signal error_s     : std_logic := '0';
    signal caso_s      : natural := 0;
begin

    dut: entity work.ALU
        generic map(W => W)
        port map(
            A_i => A_s, B_i => B_s, OP_i => OP_s,
            Y_o => Y_s, zero_o => Z_s, neg_o => N_s, carry_o => C_s, oflow_o => V_s
        );

    flags_s <= V_s & C_s & N_s & Z_s;

    estimulos: process
        file     f       : text open read_mode is VEC_FILE;
        variable l       : line;
        variable a, b, y : std_logic_vector(W-1 downto 0);
        variable op, fl  : std_logic_vector(3 downto 0);
        variable casos   : natural := 0;
        variable errores : natural := 0;
    begin
        while not endfile(f) loop
            readline(f, l);
            hread(l, a); hread(l, b); hread(l, op); hread(l, y); hread(l, fl);
            A_s <= a; B_s <= b; OP_s <= op;
            y_esp_s <= y; flags_esp_s <= fl;
            casos := casos + 1;
            caso_s <= casos;
            wait for 5 ns;
            if Y_s /= y or flags_s /= fl then
                error_s <= '1';
                errores := errores + 1;
                if errores <= 20 then
                    report "ERROR caso " & integer'image(casos) &
                           " op=" & integer'image(to_integer(unsigned(op))) &
                           " Y=" & integer'image(to_integer(unsigned(Y_s(W-1 downto 16)))) &
                           ":" & integer'image(to_integer(unsigned(Y_s(15 downto 0)))) &
                           " esperado=" & integer'image(to_integer(unsigned(y(W-1 downto 16)))) &
                           ":" & integer'image(to_integer(unsigned(y(15 downto 0)))) &
                           " VCNZ=" & integer'image(to_integer(unsigned(flags_s))) &
                           " esperado=" & integer'image(to_integer(unsigned(fl)))
                        severity error;
                end if;
            else
                error_s <= '0';
            end if;
            wait for 5 ns;
        end loop;

        report "ALU_TB_VEC W=32: " & integer'image(casos) & " casos, " &
               integer'image(errores) & " errores" severity note;
        assert errores = 0 report "ALU_TB_VEC: HAY ERRORES" severity failure;
        assert casos > 0   report "ALU_TB_VEC: no se leyeron vectores" severity failure;
        wait;
    end process;

end architecture;
