-- =============================================================================
-- Testbench del IP alu_ip (ALU de 32 bits con interfaz AXI4-Lite esclava).
-- Emula al procesador con dos procedimientos propios, axi_write y axi_read,
-- que respetan el handshake VALID/READY de cada canal (AW, W, B, AR, R).
--
-- Mapa de registros del IP:
--   0x00 A (R/W)   0x04 B (R/W)   0x08 OP (R/W, bits 3..0)
--   0x0C RESULT (R)   0x10 FLAGS (R: bit0 Z, bit1 N, bit2 C, bit3 V)
--
-- Secuencia: escribe y relee A y B, y ejecuta 17 casos dirigidos (al menos
-- uno por operación), comparando RESULT y FLAGS. Valores esperados
-- calculados con el modelo de Python de la Fase 1.
-- Al final imprime "ALU_IP_TB: <N> chequeos, <E> errores".
-- =============================================================================
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity alu_ip_tb is
end entity;

architecture tb of alu_ip_tb is
    constant AW : integer := 5;   -- 8 registros de 32 bits -> 5 bits de dirección

    constant REG_A      : natural := 16#00#;
    constant REG_B      : natural := 16#04#;
    constant REG_OP     : natural := 16#08#;
    constant REG_RESULT : natural := 16#0C#;
    constant REG_FLAGS  : natural := 16#10#;

    signal clk  : std_logic := '0';
    signal rstn : std_logic := '0';
    signal fin  : boolean   := false;   -- detiene el reloj al terminar

    -- Bus AXI4-Lite
    signal awaddr  : std_logic_vector(AW-1 downto 0) := (others => '0');
    signal awprot  : std_logic_vector(2 downto 0)    := (others => '0');
    signal awvalid : std_logic := '0';
    signal awready : std_logic;
    signal wdata   : std_logic_vector(31 downto 0)   := (others => '0');
    signal wstrb   : std_logic_vector(3 downto 0)    := (others => '1');
    signal wvalid  : std_logic := '0';
    signal wready  : std_logic;
    signal bresp   : std_logic_vector(1 downto 0);
    signal bvalid  : std_logic;
    signal bready  : std_logic := '0';
    signal araddr  : std_logic_vector(AW-1 downto 0) := (others => '0');
    signal arprot  : std_logic_vector(2 downto 0)    := (others => '0');
    signal arvalid : std_logic := '0';
    signal arready : std_logic;
    signal rdata   : std_logic_vector(31 downto 0);
    signal rresp   : std_logic_vector(1 downto 0);
    signal rvalid  : std_logic;
    signal rready  : std_logic := '0';

    -- Señales para la captura de ondas
    signal caso_s     : natural := 0;
    signal leido_s    : std_logic_vector(31 downto 0) := (others => '0');
    signal esperado_s : std_logic_vector(31 downto 0) := (others => '0');
    signal error_s    : std_logic := '0';
    signal flags_o    : std_logic_vector(3 downto 0);   -- Fase 5: salida a los LEDs

    type caso_t is record
        a, b : std_logic_vector(31 downto 0);
        op   : std_logic_vector(3 downto 0);
        y    : std_logic_vector(31 downto 0);
        f    : std_logic_vector(3 downto 0);   -- V C N Z
    end record;
    type casos_t is array (natural range <>) of caso_t;

    constant CASOS : casos_t := (
        (x"00000005", x"00000003", x"0", x"00000008", "0000"),  -- ADD
        (x"7FFFFFFF", x"00000001", x"0", x"80000000", "1010"),  -- ADD  V, N
        (x"FFFFFFFF", x"00000001", x"0", x"00000000", "0101"),  -- ADD  C, Z
        (x"00000003", x"00000005", x"1", x"FFFFFFFE", "0010"),  -- SUB  N (préstamo)
        (x"80000000", x"00000001", x"1", x"7FFFFFFF", "1100"),  -- SUB  V, C
        (x"00001234", x"00005678", x"2", x"06260060", "0000"),  -- MUL
        (x"00010000", x"00010000", x"2", x"00000000", "1101"),  -- MUL  V, C, Z
        (x"F0F0F0F0", x"0FF00FF0", x"3", x"00F000F0", "0000"),  -- AND
        (x"F0F0F0F0", x"0FF00FF0", x"4", x"FFF0FFF0", "0010"),  -- OR
        (x"F0F0F0F0", x"0FF00FF0", x"5", x"FF00FF00", "0010"),  -- XOR
        (x"12345678", x"00000000", x"6", x"EDCBA987", "0010"),  -- NOT
        (x"00000001", x"0000001F", x"7", x"80000000", "0010"),  -- SLL 31
        (x"12345678", x"80000004", x"7", x"23456780", "0000"),  -- SLL 4 (B con bit 31 en 1)
        (x"80000000", x"0000001F", x"8", x"00000001", "0000"),  -- SRL 31
        (x"80000000", x"0000001F", x"9", x"FFFFFFFF", "0010"),  -- SRA 31
        (x"12345678", x"00000004", x"A", x"23456781", "0000"),  -- ROL 4
        (x"12345678", x"00000008", x"B", x"78123456", "0000")   -- ROR 8
    );
begin

    clk <= not clk after 5 ns when not fin else '0';   -- 100 MHz, como FCLK_CLK0

    dut: entity work.alu_ip_v1_0
        generic map(
            C_S_AXI_DATA_WIDTH => 32,
            C_S_AXI_ADDR_WIDTH => AW
        )
        port map(
            FLAGS_O       => flags_o,
            s_axi_aclk    => clk,
            s_axi_aresetn => rstn,
            s_axi_awaddr  => awaddr,
            s_axi_awprot  => awprot,
            s_axi_awvalid => awvalid,
            s_axi_awready => awready,
            s_axi_wdata   => wdata,
            s_axi_wstrb   => wstrb,
            s_axi_wvalid  => wvalid,
            s_axi_wready  => wready,
            s_axi_bresp   => bresp,
            s_axi_bvalid  => bvalid,
            s_axi_bready  => bready,
            s_axi_araddr  => araddr,
            s_axi_arprot  => arprot,
            s_axi_arvalid => arvalid,
            s_axi_arready => arready,
            s_axi_rdata   => rdata,
            s_axi_rresp   => rresp,
            s_axi_rvalid  => rvalid,
            s_axi_rready  => rready
        );

    estimulos: process
        variable chequeos : natural := 0;
        variable errores  : natural := 0;
        variable dato     : std_logic_vector(31 downto 0);

        -- Escritura AXI4-Lite: dirección y dato a la vez (como el PS), espera la respuesta B.
        -- Al reanudarse tras un flanco, el proceso ve los valores previos al flanco:
        -- si READY estaba en '1', el handshake ocurrió en ese flanco.
        procedure axi_write(constant addr : in natural;
                            constant data : in std_logic_vector(31 downto 0)) is
            variable aw_ok, w_ok : boolean := false;
        begin
            awaddr  <= std_logic_vector(to_unsigned(addr, AW));
            wdata   <= data;
            awvalid <= '1';
            wvalid  <= '1';
            bready  <= '1';
            while not (aw_ok and w_ok) loop
                wait until rising_edge(clk);
                if awready = '1' then aw_ok := true; awvalid <= '0'; end if;
                if wready  = '1' then w_ok  := true; wvalid  <= '0'; end if;
            end loop;
            loop
                wait until rising_edge(clk);
                exit when bvalid = '1';
            end loop;
            bready <= '0';
            assert bresp = "00" report "axi_write: BRESP distinto de OKAY" severity error;
        end procedure;

        -- Lectura AXI4-Lite: canal AR y luego espera el dato en el canal R.
        procedure axi_read(constant addr : in  natural;
                           variable data : out std_logic_vector(31 downto 0)) is
        begin
            araddr  <= std_logic_vector(to_unsigned(addr, AW));
            arvalid <= '1';
            rready  <= '1';
            loop
                wait until rising_edge(clk);
                exit when arready = '1';
            end loop;
            arvalid <= '0';
            loop
                wait until rising_edge(clk);
                exit when rvalid = '1';
            end loop;
            data   := rdata;
            rready <= '0';
            assert rresp = "00" report "axi_read: RRESP distinto de OKAY" severity error;
        end procedure;

        -- Lee un registro y lo compara con el valor esperado.
        procedure chequear(constant addr     : in natural;
                           constant esperado : in std_logic_vector(31 downto 0);
                           constant nombre   : in string) is
            variable d : std_logic_vector(31 downto 0);
        begin
            axi_read(addr, d);
            leido_s    <= d;
            esperado_s <= esperado;
            chequeos   := chequeos + 1;
            if d /= esperado then
                errores := errores + 1;
                error_s <= '1';
                report "ERROR caso " & integer'image(caso_s) & " " & nombre &
                       ": leido=" & integer'image(to_integer(unsigned(d(31 downto 16)))) &
                       ":" & integer'image(to_integer(unsigned(d(15 downto 0)))) &
                       " esperado=" & integer'image(to_integer(unsigned(esperado(31 downto 16)))) &
                       ":" & integer'image(to_integer(unsigned(esperado(15 downto 0))))
                    severity error;
            else
                error_s <= '0';
            end if;
        end procedure;

    begin
        rstn <= '0';
        for i in 1 to 10 loop wait until rising_edge(clk); end loop;
        rstn <= '1';
        for i in 1 to 5 loop wait until rising_edge(clk); end loop;

        -- Los operandos se pueden releer
        axi_write(REG_A, x"CAFEBABE");
        axi_write(REG_B, x"0BADF00D");
        chequear(REG_A, x"CAFEBABE", "relectura A");
        chequear(REG_B, x"0BADF00D", "relectura B");

        -- Casos dirigidos: escribir A, B, OP y leer RESULT y FLAGS
        for i in CASOS'range loop
            caso_s <= i + 1;
            axi_write(REG_A,  CASOS(i).a);
            axi_write(REG_B,  CASOS(i).b);
            axi_write(REG_OP, x"0000000" & CASOS(i).op);
            chequear(REG_RESULT, CASOS(i).y, "RESULT");
            chequear(REG_FLAGS,  x"0000000" & CASOS(i).f, "FLAGS");
            -- Fase 5: el puerto de los LEDs tiene que mostrar los mismos flags
            chequeos := chequeos + 1;
            if flags_o /= CASOS(i).f then
                errores := errores + 1;
                error_s <= '1';
                report "ERROR caso " & integer'image(i + 1) & " FLAGS_O (LEDs) distinto de FLAGS" severity error;
            end if;
        end loop;

        report "ALU_IP_TB: " & integer'image(chequeos) & " chequeos, " &
               integer'image(errores) & " errores" severity note;
        assert errores = 0 report "ALU_IP_TB: HAY ERRORES" severity failure;
        fin <= true;
        wait;
    end process;

end architecture;
