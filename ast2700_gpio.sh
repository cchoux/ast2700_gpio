#!/bin/bash

VERSION="v2026.13.0"

SCU1_BASE=0x14c02000
GPIO_BASE=0x14c0b000
VERBOSE=0
TARGET=""

# Colors
C_GREEN='\033[1;32m'
C_BLUE='\033[1;36m'
C_RESET='\033[0m'

# Initialize GPIO Chip discovery
GPIO_CHIP_NUM=""
declare -A GPIO_MAP

find_gpio_chip() {
    local base_addr_hex=$(printf "%08x" "${GPIO_BASE}")

    for chip in /sys/bus/platform/devices/${base_addr_hex}.*/gpiochip*; do
        if [ -d "$chip" ]; then
            GPIO_CHIP_NUM=$(basename "$chip")
            break
        fi
    done
    [ -z "$GPIO_CHIP_NUM" ] && return

    local map_data
    map_data=$(gpioinfo "$GPIO_CHIP_NUM" 2>/dev/null | \
        sed -nE 's/^[[:space:]]*line[[:space:]]+([0-9]+):[[:space:]]*"([^"]+)".*/\1:\2/p')

    while IFS=: read -r offset name; do
        [[ -n "$offset" ]] && GPIO_MAP["$offset"]="$name"
    done <<< "$map_data"
}

get_linename() {
    local offset=$(( ($1 * 8) + $2 ))
    echo "${GPIO_MAP[$offset]}"
}

find_gpio_chip

process_group() {
    local offset=$1
    local group_name=$2
    local map_data=$(cat)

    # If target exists, skip group if not relevant
    if [[ -n "$TARGET" ]] && [[ "$group_name" != "$TARGET" ]] && ! echo "$map_data" | grep -q "$TARGET"; then
        return
    fi

    # Read SCU Register (Once per group)
    local reg_addr=$(printf "0x%x" $((SCU1_BASE + offset)))
    local reg_val=$(devmem "$reg_addr" 32 2>/dev/null)

    # Calculate Group Index for GPIO
    # A=0, B=1, ... Z=25, AA=26
    local suffix=${group_name#GPIO}
    local group_idx=0
    if [[ "$suffix" == "AA" ]]; then
        group_idx=26
    else
        local ascii=$(printf "%d" "'$suffix")
        group_idx=$((ascii - 65))
    fi

    local header_printed=0
    local pin_idx=0

    # Process line by line
    while read -r line; do
        [[ -z "$line" ]] && continue

        # Parse line into array
        read -r -a cols <<< "$line"
        local pin_name=${cols[0]}
        local ball_name=${cols[1]}

        # Check Target Match
        if [[ -n "$TARGET" ]] && [[ "$TARGET" != "$group_name" ]] && [[ "$TARGET" != "$pin_name" ]] && [[ "$TARGET" != "$ball_name" ]]; then
            ((pin_idx++))
            continue
        fi

        if (( header_printed == 0 )); then
            if (( VERBOSE == 1 )); then
                echo "----------+-------+--------------+------+--------------------------"
                echo "Group $group_name (@$reg_addr=$(printf "0x%08x" "$reg_val"))"
            fi
            header_printed=1
        fi

        # Calculate Function
        local start_bit=$((pin_idx * 4))
        local pin_val=$(( (reg_val >> start_bit) & 0x7 ))
        local func_idx=$((pin_val + 2))
        local current_func=${cols[$func_idx]}
        [[ -z "$current_func" || "$current_func" == "-" ]] && current_func="- ($pin_val)"

        # Check GPIO Status (Only if function is GPIO)
        local gpio_info=""
        if [[ "$current_func" == "$pin_name" ]]; then
            local gpio_offset=$(( 0x180 + (group_idx * 32) + (pin_idx * 4) ))
            local gpio_addr=$(printf "0x%x" $((GPIO_BASE + gpio_offset)))
            local gpio_reg=$(devmem "$gpio_addr" 32 2>/dev/null)

            local dir=$(( (gpio_reg >> 1) & 1 ))
            local dat=$(( (gpio_reg >> 13) & 1 ))
            local d_str="In"
            [[ $dir -eq 1 ]] && d_str="Out"

            if (( VERBOSE == 1 )); then
                gpio_info=" ${C_BLUE}[Dir:$d_str Val:$dat]${C_RESET} (@$gpio_addr=$(printf "0x%08x" "$gpio_reg"))"
            else
                gpio_info=" ${C_BLUE}[Dir:$d_str Val:$dat]${C_RESET}"
            fi
        fi

        local linename=$(get_linename "$group_idx" "$pin_idx")
        local l_str=""
        [[ -n "$linename" ]] && l_str=" (\"${linename}\")"

        # Print
        if (( VERBOSE == 1 )); then
            printf "%-9s | %-5s | 0x%03X[%02d:%02d] | %d    | ${C_GREEN}%s${C_RESET}%s%b\n" \
                   "$pin_name" "$ball_name" "$offset" $((start_bit+2)) "$start_bit" "$pin_val" "$current_func" "$l_str" "$gpio_info"
        else
            printf "%-14s : ${C_GREEN}%s${C_RESET}%s%b\n" "$pin_name ($ball_name)" "$current_func" "$l_str" "$gpio_info"
        fi

        ((pin_idx++))
    done <<< "$map_data"
}

# ======================================================================
# Main Execution
# ======================================================================

# Parse Args
for arg in "$@"; do
    case $arg in
        -v|--verbose) VERBOSE=1 ;;
        -h|--help)
            echo "Usage: $0 [OPTIONS] [TARGET]"
            echo "  TARGET   Pin name (GPIOA0), Ball name (C16), or Group (GPIOA)"
            echo "  -v       Verbose output (show registers)"
            exit 0
            ;;
        *) TARGET="${arg^^}" ;;
    esac
done

if (( VERBOSE == 1 )); then
    echo "AST2700 GPIO Tool ${VERSION}"
    echo "-------------------------------------------------------------------"
    echo "Pin Name  | Ball  | Reg[Bits]    | Val  | Function [GPIO Status]"
fi

# GPIO Definitions
# Format: Name Ball Func0 Func1 Func2 Func3 Func4 Func5

process_group 0x400 GPIOA <<'EOF'
GPIOA0  C16  GPIOA0 - - SD0CLK  SCL0 -
GPIOA1  C14  GPIOA1 - - SD0CDN  SDA0 -
GPIOA2  C11  GPIOA2 - - SD0CMD  SCL1 -
GPIOA3  D9   GPIOA3 - - SD0WPN  SDA1 -
GPIOA4  F14  GPIOA4 - - SD0DAT0 SCL2 -
GPIOA5  D10  GPIOA5 - - SD0DAT1 SDA2 -
GPIOA6  C12  GPIOA6 - - SD0DAT2 SCL3 -
GPIOA7  C13  GPIOA7 - - SD0DAT3 SDA3 -
EOF

process_group 0x404 GPIOB <<'EOF'
GPIOB0  AC26 GPIOB0 TACH0 THRUIN0  - -     SCMGPO0
GPIOB1  AA25 GPIOB1 TACH1 THRUOUT0 - -     SCMGPO1
GPIOB2  AB23 GPIOB2 TACH2 THRUIN1  - -     SCMGPO2
GPIOB3  U22  GPIOB3 TACH3 THRUOUT1 - -     SCMGPO3
GPIOB4  V21  GPIOB4 TACH4 -        - NCTS5 SCMGPO4
GPIOB5  N26  GPIOB5 TACH5 -        - NDCD5 SCMGPO5
GPIOB6  P25  GPIOB6 TACH6 -        - NDSR5 SCMGPO6
GPIOB7  N25  GPIOB7 TACH7 -        - NRI5  SCMGPO7
EOF

process_group 0x408 GPIOC <<'EOF'
GPIOC0  V23  GPIOC0 TACH8  -      - NDTR5 SCMGPO8
GPIOC1  W22  GPIOC1 TACH9  -      - NRTS5 SCMGPO9
GPIOC2  AB26 GPIOC2 TACH10 SALT12 - NCTS6 SCMGPO10
GPIOC3  AD26 GPIOC3 TACH11 SALT13 - NDCD6 SCMGPO11
GPIOC4  P26  GPIOC4 TACH12 SALT14 - NDSR6 SCMGPI0
GPIOC5  AE26 GPIOC5 TACH13 SALT15 - NRI6  SCMGPI1
GPIOC6  AF26 GPIOC6 TACH14 PME#   - NDTR6 SCMGPI2
GPIOC7  AF25 GPIOC7 TACH15 SMI#   - NRTS6 SCMGPI3
EOF

process_group 0x40C GPIOD <<'EOF'
GPIOD0  AE25 GPIOD0 PWM0 SIOPBON    - - HPM0GPI0
GPIOD1  AD25 GPIOD1 PWM1 SIOPBIN    - - HPM0GPI1
GPIOD2  AF23 GPIOD2 PWM2 SIOSCIN    - - HPM0GPI2
GPIOD3  AF20 GPIOD3 PWM3 SIOS3N     - - HPM0GPI3
GPIOD4  AF21 GPIOD4 PWM4 SIOS5N     - - HPM0GPO0
GPIOD5  AE21 GPIOD5 PWM5 SIOPWREQN  - - HPM0GPO1
GPIOD6  AE23 GPIOD6 PWM6 SIOONCTRLN - - HPM0GPO2
GPIOD7  AD22 GPIOD7 PWM7 SIOPWRGD   - - HPM0GPO3
EOF

process_group 0x410 GPIOE <<'EOF'
GPIOE0  AF17 GPIOE0 NCTS0 - - - -
GPIOE1  AA16 GPIOE1 NDCD0 - - - -
GPIOE2  Y16  GPIOE2 NDSR0 - - - -
GPIOE3  V17  GPIOE3 NRI0  - - - -
GPIOE4  J13  GPIOE4 NDTR0 - - - -
GPIOE5  AB16 GPIOE5 NRTS0 - - - -
GPIOE6  AC16 GPIOE6 TXD0  - - - -
GPIOE7  AF16 GPIOE7 RXD0  - - - -
EOF

process_group 0x414 GPIOF <<'EOF'
GPIOF0  AA15 GPIOF0 NCTS1 -     - - HPM1GPO0
GPIOF1  AB15 GPIOF1 NDCD1 -     - - HPM1GPO1
GPIOF2  AC15 GPIOF2 NDSR1 SALT2 - - -
GPIOF3  AD14 GPIOF3 NRI1  SALT3 - - -
GPIOF4  Y15  GPIOF4 NDTR1 -     - - HPM1GPO2
GPIOF5  AA14 GPIOF5 NRTS1 -     - - -
GPIOF6  W16  GPIOF6 TXD1  -     - - -
GPIOF7  V16  GPIOF7 RXD1  -     - - -
EOF

process_group 0x418 GPIOG <<'EOF'
GPIOG0  AB18 GPIOG0 TXD2 -        -     -     -
GPIOG1  AC18 GPIOG1 RXD2 -        -     SCL12 -
GPIOG2  K13  GPIOG2 TXD3 WDTRST0N PWM8  -     -
GPIOG3  AA17 GPIOG3 RXD3 WDTRST1N PWM9  SDA12 -
GPIOG4  AB17 GPIOG4 TXD5 WDTRST2N PWM10 SCL13 -
GPIOG5  AD16 GPIOG5 RXD5 WDTRST3N PWM11 SDA13 -
GPIOG6  AC17 GPIOG6 TXD6 SALT0    PWM12 SCL14 -
GPIOG7  AD17 GPIOG7 RXD6 SALT1    PWM13 SDA14 -
EOF

process_group 0x41C GPIOH <<'EOF'
GPIOH0  AE16 GPIOH0 TXD7   SCL15    PWM14     -          -
GPIOH1  AE17 GPIOH1 RXD7   SDA15    PWM15     -          -
GPIOH2  AB24 GPIOH2 SGPM1O WDTRST7N PESGWAKEN SFF8485I0B HPM1GPI2
GPIOH3  W26  GPIOH3 SGPM1I -        -         SFF8485I1B HPM1GPI3
EOF

process_group 0x420 GPIOI <<'EOF'
GPIOI0  W25  GPIOI0 HVI3C12SCL SCL12 - - -
GPIOI1  Y23  GPIOI1 HVI3C12SDA SDA12 - - -
GPIOI2  Y24  GPIOI2 HVI3C13SCL SCL13 - - -
GPIOI3  W21  GPIOI3 HVI3C13SDA SDA13 - - -
GPIOI4  AA23 GPIOI4 HVI3C14SCL SCL14 - - -
GPIOI5  AC22 GPIOI5 HVI3C14SDA SDA14 - - -
GPIOI6  AB22 GPIOI6 HVI3C15SCL SCL15 - - -
GPIOI7  Y21  GPIOI7 HVI3C15SDA SDA15 - - -
EOF

process_group 0x424 GPIOJ <<'EOF'
GPIOJ0  AE20 GPIOJ0 I3CSCL4 - - - -
GPIOJ1  AF19 GPIOJ1 I3CSDA4 - - - -
GPIOJ2  Y22  GPIOJ2 I3CSCL5 - - - -
GPIOJ3  AA20 GPIOJ3 I3CSDA5 - - - -
GPIOJ4  AA22 GPIOJ4 I3CSCL6 - - - -
GPIOJ5  AB20 GPIOJ5 I3CSDA6 - - - -
GPIOJ6  AF18 GPIOJ6 I3CSCL7 - - - -
GPIOJ7  AE19 GPIOJ7 I3CSDA7 - - - -
EOF

process_group 0x428 GPIOK <<'EOF'
GPIOK0  AD20 GPIOK0 I3CSCL8  FSI0CLK  - - -
GPIOK1  AC20 GPIOK1 I3CSDA8  FSI0DATA - - -
GPIOK2  AA21 GPIOK2 I3CSCL9  FSI1CLK  - - -
GPIOK3  AB21 GPIOK3 I3CSDA9  FSI1DATA - - -
GPIOK4  AC19 GPIOK4 I3CSCL10 FSI2CLK  - - -
GPIOK5  AE18 GPIOK5 I3CSDA10 FSI2DATA - - -
GPIOK6  AD19 GPIOK6 I3CSCL11 FSI3CLK  - - -
GPIOK7  AD18 GPIOK7 I3CSDA11 FSI3DATA - - -
EOF

process_group 0x42C GPIOL <<'EOF'
GPIOL0  U25  GPIOL0 HVI3C0SCL SCL8  - - -
GPIOL1  U26  GPIOL1 HVI3C0SDA SDA8  - - -
GPIOL2  Y26  GPIOL2 HVI3C1SCL SCL9  - - -
GPIOL3  AA24 GPIOL3 HVI3C1SDA SDA9  - - -
GPIOL4  R25  GPIOL4 HVI3C2SCL SCL10 - - -
GPIOL5  AA26 GPIOL5 HVI3C2SDA SDA10 - - -
GPIOL6  R26  GPIOL6 HVI3C3SCL SCL11 - - -
GPIOL7  Y25  GPIOL7 HVI3C3SDA SDA11 - - -
EOF

process_group 0x430 GPIOM <<'EOF'
GPIOM0  B16  GPIOM0 ESPID0   LAD0    -      - -
GPIOM1  D14  GPIOM1 ESPID1   LAD1    -      - -
GPIOM2  B15  GPIOM2 ESPID2   LAD2    -      - -
GPIOM3  B14  GPIOM3 ESPID3   LAD3    -      - -
GPIOM4  C17  GPIOM4 ESPICK   LCLK    OSCCLK - -
GPIOM5  B13  GPIOM5 ESPICSN  LFRAMEN -      - -
GPIOM6  E14  GPIOM6 ESPIALTN LSIRQN  -      - -
GPIOM7  C15  GPIOM7 ESPIRSTN LPCRSTN -      - -
EOF

process_group 0x434 GPION <<'EOF'
GPION0  D24  GPION0 SPI0CK   - -    - -
GPION1  B23  GPION1 SPI0MOSI - -    - -
GPION2  B22  GPION2 SPI0MISO - -    - -
GPION3  C23  GPION3 SPI0DQ2  - -    - -
GPION4  B18  GPION4 SPI0DQ3  - -    - -
GPION5  B21  GPION5 SPI0CS1  - -    - -
GPION6  M15  GPION6 SPI0ABR  - TXD8 - -
GPION7  B19  GPION7 SPI0WPN  - RXD8 - -
EOF

process_group 0x438 GPIOO <<'EOF'
GPIOO0  B26  GPIOO0 SPI1CK   - TXD9  -        -
GPIOO1  A25  GPIOO1 SPI1MOSI - RXD9  -        -
GPIOO2  A24  GPIOO2 SPI1MISO - TXD10 -        -
GPIOO3  B24  GPIOO3 SPI1DQ2  - RXD10 -        -
GPIOO4  E26  GPIOO4 SPI1DQ3  - TXD11 -        -
GPIOO5  A21  GPIOO5 SPI1CS1  - RXD11 -        -
GPIOO6  A19  GPIOO6 SPI1ABR  - -     THRUIN2  -
GPIOO7  A18  GPIOO7 SPI1WPN  - -     THRUOUT2 -
EOF

process_group 0x43C GPIOP <<'EOF'
GPIOP0  D26  GPIOP0 SPI2CS0N - - -        -
GPIOP1  C26  GPIOP1 SPI2CK   - - -        -
GPIOP2  A23  GPIOP2 SPI2MOSI - - -        -
GPIOP3  A22  GPIOP3 SPI2MISO - - -        -
GPIOP4  B25  GPIOP4 SPI2DQ2  - - THRUIN3  -
GPIOP5  F26  GPIOP5 SPI2DQ3  - - THRUOUT3 -
GPIOP6  A26  GPIOP6 SPI2CS1N - - -        HPM1GPO3
GPIOP7  A14  GPIOP7 FWSPIABR - - -        -
EOF

process_group 0x440 GPIOQ <<'EOF'
GPIOQ0  E10  GPIOQ0 MDIO2      PE2SGRSTN - - -
GPIOQ1  E13  GPIOQ1 MDC2       -         - - -
GPIOQ2  D12  GPIOQ2 MNTRST13v3 -         - - -
GPIOQ3  F10  GPIOQ3 MTCK13v3   -         - - -
GPIOQ4  E11  GPIOQ4 MTMS13v3   -         - - -
GPIOQ5  F11  GPIOQ5 MTDI13v3   -         - - -
GPIOQ6  F13  GPIOQ6 MTDO13v3   -         - - -
GPIOQ7  N15  GPIOQ7 FWSPIWPN   -         - - -
EOF

process_group 0x444 GPIOR <<'EOF'
GPIOR0  C20  GPIOR0 RGMII0RXCK  RMII0RCLKI - - -
GPIOR1  C19  GPIOR1 RGMII0RXCTL -          - - -
GPIOR2  A8   GPIOR2 RGMII0RXD0  RMII0RXD0  - - -
GPIOR3  R14  GPIOR3 RGMII0RXD1  RMII0RXD1  - - -
GPIOR4  A7   GPIOR4 RGMII0RXD2  RMII0CRSDV - - -
GPIOR5  P14  GPIOR5 RGMII0RXD3  RMII0RXER  - - -
GPIOR6  D20  GPIOR6 RGMII0TXCK  RMII0RCLKO - - -
GPIOR7  A6   GPIOR7 RGMII0TXCTL RMII0TXEN  - - -
EOF

process_group 0x448 GPIOS <<'EOF'
GPIOS0  B6   GPIOS0 RGMII0TXD0 RMII0TXD0 - - -
GPIOS1  N14  GPIOS1 RGMII0TXD1 RMII0TXD1 - - -
GPIOS2  B7   GPIOS2 RGMII0TXD2 -         - - -
GPIOS3  B8   GPIOS3 RGMII0TXD3 -         - - -
GPIOS4  B9   GPIOS4 MDC0       -         - - -
GPIOS5  M14  GPIOS5 MDIO0      -         - - -
GPIOS6  J11  GPIOS6 VGAHS      -         - - -
GPIOS7  E7   GPIOS7 VGAVS      -         - - -
EOF

process_group 0x44C GPIOT <<'EOF'
GPIOT0  D19  GPIOT0 RGMII1RXCK  RMII1RCLKI - SGPM1CK -
GPIOT1  B11  GPIOT1 RGMII1RXCTL -          - -       SGPSLD
GPIOT2  D15  GPIOT2 RGMII1RXD0  RMII1RXD0  - TXD3    -
GPIOT3  B12  GPIOT3 RGMII1RXD1  RMII1RXD1  - RXD3    -
GPIOT4  B10  GPIOT4 RGMII1RXD2  RMII1CRSDV - SGPM1LD -
GPIOT5  P13  GPIOT5 RGMII1RXD3  RMII1RXER  - -       -
GPIOT6  C18  GPIOT6 RGMII1TXCK  RMII1RCLKO - -       SGPSCK
GPIOT7  C6   GPIOT7 RGMII1TXCTL RMII1TXEN  - -       -
EOF

process_group 0x450 GPIOU <<'EOF'
GPIOU0  C7   GPIOU0 RGMII1TXD0 RMII1TXD0 - SGPM1O -
GPIOU1  D7   GPIOU1 RGMII1TXD1 RMII1TXD1 - SGPM1I -
GPIOU2  N13  GPIOU2 RGMII1TXD2 -         - -      SGPSO
GPIOU3  C8   GPIOU3 RGMII1TXD3 -         - -      SGPSI
GPIOU4  C9   GPIOU4 MDC1       -         - -      -
GPIOU5  C10  GPIOU5 MDIO1      -         - -      -
GPIOU6  M16  GPIOU6 FWSPIDQ2   -         - -      -
GPIOU7  A15  GPIOU7 FWSPIDQ3   -         - -      -
EOF

process_group 0x454 GPIOV <<'EOF'
GPIOV0  G11  GPIOV0 SCL0 LTPIPSSCL0 - - -
GPIOV1  H7   GPIOV1 SDA0 LTPIPSSDA0 - - -
GPIOV2  H8   GPIOV2 SCL1 LTPIPSSCL1 - - -
GPIOV3  H9   GPIOV3 SDA1 LTPIPSSDA1 - - -
GPIOV4  H10  GPIOV4 SCL2 LTPIPSSCL2 - - -
GPIOV5  H11  GPIOV5 SDA2 LTPIPSSDA2 - - -
GPIOV6  J9   GPIOV6 SCL3 LTPIPSSCL3 - - -
GPIOV7  J10  GPIOV7 SDA3 LTPIPSSDA3 - - -
EOF

process_group 0x458 GPIOW <<'EOF'
GPIOW0  E9   GPIOW0 SCL4 - - - -
GPIOW1  F9   GPIOW1 SDA4 - - - -
GPIOW2  F8   GPIOW2 SCL5 - - - -
GPIOW3  M13  GPIOW3 SDA5 - - - -
GPIOW4  F7   GPIOW4 SCL6 - - - -
GPIOW5  D8   GPIOW5 SDA6 - - - -
GPIOW6  E8   GPIOW6 SCL7 - - - -
GPIOW7  L12  GPIOW7 SDA7 - - - -
EOF

process_group 0x45C GPIOX <<'EOF'
GPIOX0  F12  GPIOX0 SCL8  -          - - -
GPIOX1  E12  GPIOX1 SDA8  -          - - -
GPIOX2  J12  GPIOX2 SCL9  -          - - -
GPIOX3  G7   GPIOX3 SDA9  CANBUSSTBY - - -
GPIOX4  G8   GPIOX4 SCL10 CANBUSTX   - - -
GPIOX5  G9   GPIOX5 SDA10 CANBUSRX   - - -
GPIOX6  G10  GPIOX6 SCL11 -          - - -
GPIOX7  K12  GPIOX7 SDA11 -          - - -
EOF

process_group 0x460 GPIOY <<'EOF'
GPIOY0  W17  ADC0 GPIOY0 SALT4  - - -
GPIOY1  V18  ADC1 GPIOY1 SALT5  - - -
GPIOY2  W18  ADC2 GPIOY2 SALT6  - - -
GPIOY3  Y17  ADC3 GPIOY3 SALT7  - - -
GPIOY4  AA18 ADC4 GPIOY4 SALT8  - - -
GPIOY5  AA13 ADC5 GPIOY5 SALT9  - - -
GPIOY6  Y18  ADC6 GPIOY6 SALT10 - - -
GPIOY7  AA12 ADC7 GPIOY7 SALT11 - - -
EOF

process_group 0x464 GPIOZ <<'EOF'
GPIOZ0  W20  ADC8  GPIOZ0 -          - - -
GPIOZ1  V20  ADC9  GPIOZ1 -          - - -
GPIOZ2  Y11  ADC10 GPIOZ2 -          - - -
GPIOZ3  V14  ADC11 GPIOZ3 -          - - -
GPIOZ4  V19  ADC12 GPIOZ4 -          - - -
GPIOZ5  W14  ADC13 GPIOZ5 AUXPWRGOOD - - -
GPIOZ6  Y20  ADC14 GPIOZ6 -          - - -
GPIOZ7  AB19 ADC15 GPIOZ7 -          - - -
EOF

process_group 0x468 GPIOAA <<'EOF'
GPIOAA0 U21  GPIOAA0 SGPM0CK  SFF8485CKA NCTS2    MACLINK0   -
GPIOAA1 T24  GPIOAA1 SGPM0LD  SFF8485LDA NDCD2    MACLINK2   -
GPIOAA2 V24  GPIOAA2 SGPM0LDR HBLEDN     -        -          -
GPIOAA3 V22  GPIOAA3 SGPM0O   SFF8485I0A NDSR2    -          -
GPIOAA4 T23  GPIOAA4 SGPM0I   SFF8485I1A NRI2     -          -
GPIOAA5 AC25 GPIOAA5 SGPM1CK  WDTRST4N   NDTR2    SFF8485CKB -
GPIOAA6 AB25 GPIOAA6 SGPM1LD  WDTRST5N   NRTS2    SFF8485LDB HPM1GPI0
GPIOAA7 AC24 GPIOAA7 SGPM1LDR WDTRST6N   MACLINK1 -          HPM1GPI1
EOF

if (( VERBOSE == 1 )); then
    echo "-------------------------------------------------------------------"
    echo ""
fi
