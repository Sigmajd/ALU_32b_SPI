import cocotb
from cocotb.triggers import Timer


async def spi_pulse(dut, enable, cs_n, mosi):
    # ui_in[0]=enable, ui_in[1]=sck, ui_in[2]=cs_n, ui_in[3]=mosi
    base = (enable & 1) | ((cs_n & 1) << 2) | ((mosi & 1) << 3)
    dut.ui_in.value = base
    await Timer(50, unit="ns")
    dut.ui_in.value = base | (1 << 1)  # Flanco ascendente de SCK
    await Timer(50, unit="ns")
    miso = int(dut.uo_out.value) & 1
    dut.ui_in.value = base
    await Timer(50, unit="ns")
    return miso


@cocotb.test()
async def test_project(dut):
    dut.ena.value = 1
    dut.clk.value = 0
    dut.rst_n.value = 1
    dut.uio_in.value = 0
    dut.ui_in.value = 0b0100  # cs_n = 1, enable = 0
    await Timer(100, unit="ns")

    # 2 pulsos de limpieza síncrona con cs_n = 1 para inicializar flip-flops en GL_TEST
    await spi_pulse(dut, enable=0, cs_n=1, mosi=0)
    await spi_pulse(dut, enable=0, cs_n=1, mosi=0)

    # Construir trama de 98 bits: OP=000 (ADD), A=15, B=27 -> Resultado esperado = 42
    op = 0b000
    a = 15
    b = 27
    word67 = (op << 64) | (a << 32) | b
    bits = [(word67 >> i) & 1 for i in range(66, -1, -1)] + [0] * 31

    result = 0
    for cycle, bit in enumerate(bits):
        miso = await spi_pulse(dut, enable=1, cs_n=0, mosi=bit)
        if cycle >= 66:
            result = (result << 1) | miso

    uo = int(dut.uo_out.value)
    carry_out = (uo >> 1) & 1
    overflow = (uo >> 2) & 1
    zero = (uo >> 3) & 1

    # Liberar CS_N
    dut.ui_in.value = 0b0100
    await Timer(100, unit="ns")

    assert result == 42, f"Esperado 42, obtenido {result}"
    assert carry_out == 0
    assert overflow == 0
    assert zero == 0
