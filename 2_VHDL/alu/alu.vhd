-- =============================================================================
-- ALU combinacional parametrizable (Fase 1 del TP de Microarquitecturas y Softcores)
-- Basada en la ALU del TP de la materia FPGA, con las correcciones de la Fase 1:
--   * W = 32 por defecto (debe ser potencia de 2).
--   * La cantidad de shift/rotación usa solo los log2(W) bits bajos de B_i
--     (antes hacía to_integer(B_i), que desborda integer con W = 32).
--   * Flag C de MUL corregido (C = 1 si la parte alta sin signo NO es cero).
--   * Flag V de MUL calculado sobre el producto CON signo.
--   * Todo con variables: sin señales intermedias asignadas dentro del proceso.
--
-- Operaciones (OP_i):
--   0000 ADD  Y = A + B            C = acarreo,              V = desborde con signo
--   0001 SUB  Y = A - B            C = NOT préstamo (ARM),   V = desborde con signo
--   0010 MUL  Y = (A * B)[W-1:0]   C = parte alta sin signo /= 0,
--                                  V = el producto con signo no entra en W bits
--   0011 AND  0100 OR  0101 XOR  0110 NOT (B ignorado)
--   0111 SLL  1000 SRL  1001 SRA  1010 ROL  1011 ROR   (cantidad = B[log2(W)-1:0])
--   1100..1111: Y = 0
-- Flags Z y N para todas las operaciones; C y V valen 0 fuera de ADD/SUB/MUL.
-- =============================================================================
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity ALU is
    generic(
        W : integer := 32
    );
    port(
        A_i     : in  std_logic_vector(W-1 downto 0);
        B_i     : in  std_logic_vector(W-1 downto 0);
        OP_i    : in  std_logic_vector(3 downto 0);

        Y_o     : out std_logic_vector(W-1 downto 0);
        zero_o  : out std_logic;
        neg_o   : out std_logic;
        carry_o : out std_logic;
        oflow_o : out std_logic
    );
end entity;

architecture ALU_arq of ALU is

    -- log2 entero (techo) para dimensionar la cantidad de desplazamiento
    function clog2(n : positive) return natural is
        variable r : natural := 0;
        variable v : natural := 1;
    begin
        while v < n loop
            v := v * 2;
            r := r + 1;
        end loop;
        return r;
    end function;

    constant SH : natural := clog2(W);

    constant OP_ADD : std_logic_vector(3 downto 0) := "0000";
    constant OP_SUB : std_logic_vector(3 downto 0) := "0001";
    constant OP_MUL : std_logic_vector(3 downto 0) := "0010";
    constant OP_AND : std_logic_vector(3 downto 0) := "0011";
    constant OP_OR  : std_logic_vector(3 downto 0) := "0100";
    constant OP_XOR : std_logic_vector(3 downto 0) := "0101";
    constant OP_NOT : std_logic_vector(3 downto 0) := "0110";
    constant OP_SLL : std_logic_vector(3 downto 0) := "0111";
    constant OP_SRL : std_logic_vector(3 downto 0) := "1000";
    constant OP_SRA : std_logic_vector(3 downto 0) := "1001";
    constant OP_ROL : std_logic_vector(3 downto 0) := "1010";
    constant OP_ROR : std_logic_vector(3 downto 0) := "1011";

begin

    assert W >= 2 and 2**SH = W
        report "ALU: W debe ser potencia de 2 (>= 2)" severity failure;

    process(A_i, B_i, OP_i)
        variable res_v  : unsigned(W downto 0);        -- +1 bit para el acarreo
        variable prod_v : unsigned(2*W-1 downto 0);    -- producto sin signo
        variable hi_u   : unsigned(W-1 downto 0);      -- parte alta sin signo
        variable hi_s   : unsigned(W-1 downto 0);      -- parte alta con signo
        variable y_v    : std_logic_vector(W-1 downto 0);
        variable c_v    : std_logic;
        variable v_v    : std_logic;
        variable n_sh   : natural range 0 to W-1;      -- cantidad de shift
    begin
        y_v  := (others => '0');
        c_v  := '0';
        v_v  := '0';
        n_sh := to_integer(unsigned(B_i(SH-1 downto 0)));

        case OP_i is
            when OP_ADD =>
                res_v := ('0' & unsigned(A_i)) + ('0' & unsigned(B_i));
                y_v   := std_logic_vector(res_v(W-1 downto 0));
                c_v   := res_v(W);
                -- signos iguales en A y B y distinto en Y
                v_v   := (A_i(W-1) and B_i(W-1) and not y_v(W-1)) or
                         (not A_i(W-1) and not B_i(W-1) and y_v(W-1));

            when OP_SUB =>
                res_v := ('0' & unsigned(A_i)) - ('0' & unsigned(B_i));
                y_v   := std_logic_vector(res_v(W-1 downto 0));
                c_v   := not res_v(W);   -- C = 1 si no hubo préstamo (A >= B)
                -- signos distintos en A y B y signo de Y distinto al de A
                v_v   := (A_i(W-1) and not B_i(W-1) and not y_v(W-1)) or
                         (not A_i(W-1) and B_i(W-1) and y_v(W-1));

            when OP_MUL =>
                prod_v := unsigned(A_i) * unsigned(B_i);
                y_v    := std_logic_vector(prod_v(W-1 downto 0));
                hi_u   := prod_v(2*W-1 downto W);
                -- C: el producto sin signo no entra en W bits
                if hi_u /= 0 then c_v := '1'; end if;
                -- Parte alta del producto con signo a partir del sin signo:
                -- hi_s = hi_u - (A<0 ? B : 0) - (B<0 ? A : 0)   (mod 2^W)
                -- Evita instanciar un segundo multiplicador.
                hi_s := hi_u;
                if A_i(W-1) = '1' then hi_s := hi_s - unsigned(B_i); end if;
                if B_i(W-1) = '1' then hi_s := hi_s - unsigned(A_i); end if;
                -- V: la parte alta con signo no es la extensión de signo de Y
                if y_v(W-1) = '0' then
                    if hi_s /= 0 then v_v := '1'; end if;
                else
                    if (not hi_s) /= 0 then v_v := '1'; end if;
                end if;

            when OP_AND => y_v := A_i and B_i;
            when OP_OR  => y_v := A_i or  B_i;
            when OP_XOR => y_v := A_i xor B_i;
            when OP_NOT => y_v := not A_i;

            when OP_SLL => y_v := std_logic_vector(shift_left (unsigned(A_i), n_sh));
            when OP_SRL => y_v := std_logic_vector(shift_right(unsigned(A_i), n_sh));
            when OP_SRA => y_v := std_logic_vector(shift_right(signed(A_i),   n_sh));
            when OP_ROL => y_v := std_logic_vector(rotate_left (unsigned(A_i), n_sh));
            when OP_ROR => y_v := std_logic_vector(rotate_right(unsigned(A_i), n_sh));

            when others => null;
        end case;

        Y_o <= y_v;
        if unsigned(y_v) = 0 then zero_o <= '1'; else zero_o <= '0'; end if;
        neg_o   <= y_v(W-1);
        carry_o <= c_v;
        oflow_o <= v_v;
    end process;

end architecture;
