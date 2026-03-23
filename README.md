# ASPEED AST2700 GPIO & Pinmux Debug Tool

A shell utility to debug GPIO status and Pinmux configurations on the ASPEED AST2700 BMC.

## 📦 Usage

### 1. Basic Pin/Group Lookup
```bash
# Check all pins in a group (e.g., GPIOD)
./ast2700_gpio.sh gpioe

# Output Example:
GPIOE0 (AF17)  : GPIOE0 [Dir:In Val:0]
GPIOE1 (AA16)  : GPIOE1 [Dir:In Val:0]
GPIOE2 (Y16)   : GPIOE2 [Dir:In Val:1]
GPIOE3 (V17)   : GPIOE3 [Dir:In Val:1]
GPIOE4 (J13)   : GPIOE4 [Dir:In Val:0]
GPIOE5 (AB16)  : GPIOE5 [Dir:In Val:0]
GPIOE6 (AC16)  : TXD0
GPIOE7 (AF16)  : RXD0
```

### 2. Verbose Mode
Use `-v` to see the actual physical addresses and register values, useful for identifying hardware vs. software configuration mismatches.

```bash
./ast2700_gpio.sh gpioe -v

# Output Example:
AST2700 GPIO Tool v2025.52.0
-------------------------------------------------------------------
Pin Name  | Ball  | Reg[Bits]    | Val  | Function [GPIO Status]
----------+-------+--------------+------+--------------------------
Group GPIOE (@0x14c02410=0x11000000)
GPIOE0    | AF17  | 0x410[02:00] | 0    | GPIOE0 [Dir:In Val:0] (@0x14c0b200=0x00000000)
GPIOE1    | AA16  | 0x410[06:04] | 0    | GPIOE1 [Dir:In Val:0] (@0x14c0b204=0x00000000)
GPIOE2    | Y16   | 0x410[10:08] | 0    | GPIOE2 [Dir:In Val:1] (@0x14c0b208=0x00002000)
GPIOE3    | V17   | 0x410[14:12] | 0    | GPIOE3 [Dir:In Val:1] (@0x14c0b20c=0x00002000)
GPIOE4    | J13   | 0x410[18:16] | 0    | GPIOE4 [Dir:In Val:0] (@0x14c0b210=0x00000000)
GPIOE5    | AB16  | 0x410[22:20] | 0    | GPIOE5 [Dir:In Val:0] (@0x14c0b214=0x00000000)
GPIOE6    | AC16  | 0x410[26:24] | 1    | TXD0
```
