#include <stdint.h>

#include "bt_uart.h"
#include "temp_timer.h"
#include "tm4c123gh6pm.h"

#ifdef __ICCARM__
#pragma language=extended
#define IAR_ROOT          __root
#define IAR_SECTION(sec)  @ sec
#else
#define IAR_ROOT
#define IAR_SECTION(sec)
#endif

void ResetISR(void);
static void NmiSR(void);
static void FaultISR(void);
static void IntDefaultHandler(void);

extern void __iar_program_start(void);

/* 2 KB 8-byte-aligned system stack (generous room for snprintf) */
#ifdef __ICCARM__
#pragma data_alignment=8
#endif
static uint32_t pui32Stack[512] IAR_SECTION(".noinit");

typedef union {
  void (*pfnHandler)(void);
  void *pPtr;
} uVectorEntry;

IAR_ROOT const uVectorEntry __vector_table[] IAR_SECTION(".intvec") = {
    {.pPtr = &pui32Stack[512]},
                                            /* 0:  Initial stack pointer     */
    ResetISR,                               /* 1:  Reset handler             */
    NmiSR,                                  /* 2:  NMI handler               */
    FaultISR,                               /* 3:  Hard fault handler        */
    IntDefaultHandler,                      /* 4:  MPU fault handler         */
    IntDefaultHandler,                      /* 5:  Bus fault handler         */
    IntDefaultHandler,                      /* 6:  Usage fault handler       */
    0,                                      /* 7:  Reserved                  */
    0,                                      /* 8:  Reserved                  */
    0,                                      /* 9:  Reserved                  */
    0,                                      /* 10: Reserved                  */
    IntDefaultHandler,                      /* 11: SVCall handler            */
    IntDefaultHandler,                      /* 12: Debug monitor handler     */
    0,                                      /* 13: Reserved                  */
    IntDefaultHandler,                      /* 14: PendSV handler            */
    Timer_TickHandler,                      /* 15: SysTick handler (1 ms)    */
    IntDefaultHandler,                      /* 16: GPIO Port A               */
    IntDefaultHandler,                      /* 17: GPIO Port B               */
    IntDefaultHandler,                      /* 18: GPIO Port C               */
    IntDefaultHandler,                      /* 19: GPIO Port D               */
    IntDefaultHandler,                      /* 20: GPIO Port E               */
    IntDefaultHandler,                      /* 21: UART0 Rx and Tx           */
    UART1_Handler,                          /* 22: UART1 Rx and Tx (HC-05)   */
    IntDefaultHandler,                      /* 23: SSI0 Rx and Tx            */
    IntDefaultHandler,                      /* 24: I2C0 Master and Slave     */
    IntDefaultHandler,                      /* 25: PWM Fault                 */
    IntDefaultHandler,                      /* 26: PWM Generator 0           */
    IntDefaultHandler,                      /* 27: PWM Generator 1           */
    IntDefaultHandler,                      /* 28: PWM Generator 2           */
    IntDefaultHandler,                      /* 29: Quadrature Encoder 0      */
    IntDefaultHandler,                      /* 30: ADC Sequence 0            */
    IntDefaultHandler,                      /* 31: ADC Sequence 1            */
    IntDefaultHandler,                      /* 32: ADC Sequence 2            */
    IntDefaultHandler,                      /* 33: ADC Sequence 3            */
    IntDefaultHandler,                      /* 34: Watchdog timer            */
    IntDefaultHandler,                      /* 35: Timer 0 subtimer A        */
    IntDefaultHandler,                      /* 36: Timer 0 subtimer B        */
    IntDefaultHandler,                      /* 37: Timer 1 subtimer A        */
    IntDefaultHandler,                      /* 38: Timer 1 subtimer B        */
    IntDefaultHandler,                      /* 39: Timer 2 subtimer A        */
    IntDefaultHandler,                      /* 40: Timer 2 subtimer B        */
    IntDefaultHandler,                      /* 41: Analog Comparator 0       */
    IntDefaultHandler,                      /* 42: Analog Comparator 1       */
    IntDefaultHandler,                      /* 43: Analog Comparator 2       */
    IntDefaultHandler,                      /* 44: System Control            */
    IntDefaultHandler,                      /* 45: FLASH Control             */
    IntDefaultHandler,                      /* 46: GPIO Port F               */
    IntDefaultHandler,                      /* 47: GPIO Port G               */
    IntDefaultHandler,                      /* 48: GPIO Port H               */
    IntDefaultHandler,                      /* 49: UART2 Rx and Tx           */
    IntDefaultHandler,                      /* 50: SSI1 Rx and Tx            */
    IntDefaultHandler,                      /* 51: Timer 3 subtimer A        */
    IntDefaultHandler,                      /* 52: Timer 3 subtimer B        */
    IntDefaultHandler,                      /* 53: I2C1 Master and Slave     */
    IntDefaultHandler,                      /* 54: Quadrature Encoder 1      */
    IntDefaultHandler,                      /* 55: CAN0                      */
    IntDefaultHandler,                      /* 56: CAN1                      */
    0,                                      /* 57: Reserved                  */
    0,                                      /* 58: Reserved                  */
    IntDefaultHandler,                      /* 59: Hibernate                 */
    IntDefaultHandler,                      /* 60: USB0                      */
    IntDefaultHandler,                      /* 61: PWM Generator 3           */
    IntDefaultHandler,                      /* 62: uDMA Software Transfer    */
    IntDefaultHandler,                      /* 63: uDMA Error                */
    IntDefaultHandler,                      /* 64: ADC1 Sequence 0           */
    IntDefaultHandler,                      /* 65: ADC1 Sequence 1           */
    IntDefaultHandler,                      /* 66: ADC1 Sequence 2           */
    IntDefaultHandler,                      /* 67: ADC1 Sequence 3           */
    0,                                      /* 68: Reserved                  */
    0,                                      /* 69: Reserved                  */
    IntDefaultHandler,                      /* 70: GPIO Port J               */
    IntDefaultHandler,                      /* 71: GPIO Port K               */
    IntDefaultHandler,                      /* 72: GPIO Port L               */
    IntDefaultHandler,                      /* 73: SSI2 Rx and Tx            */
    IntDefaultHandler,                      /* 74: SSI3 Rx and Tx            */
    IntDefaultHandler,                      /* 75: UART3 Rx and Tx           */
    IntDefaultHandler,                      /* 76: UART4 Rx and Tx           */
    IntDefaultHandler,                      /* 77: UART5 Rx and Tx           */
    IntDefaultHandler,                      /* 78: UART6 Rx and Tx           */
    IntDefaultHandler,                      /* 79: UART7 Rx and Tx           */
    0,                                      /* 80: Reserved                  */
    0,                                      /* 81: Reserved                  */
    0,                                      /* 82: Reserved                  */
    0,                                      /* 83: Reserved                  */
    IntDefaultHandler,                      /* 84: I2C2 Master and Slave     */
    IntDefaultHandler,                      /* 85: I2C3 Master and Slave     */
    IntDefaultHandler,                      /* 86: Timer 4 subtimer A        */
    IntDefaultHandler,                      /* 87: Timer 4 subtimer B        */
    0,                                      /* 88: Reserved                  */
    0,                                      /* 89: Reserved                  */
    0,                                      /* 90: Reserved                  */
    0,                                      /* 91: Reserved                  */
    0,                                      /* 92: Reserved                  */
    0,                                      /* 93: Reserved                  */
    0,                                      /* 94: Reserved                  */
    0,                                      /* 95: Reserved                  */
    0,                                      /* 96: Reserved                  */
    0,                                      /* 97: Reserved                  */
    0,                                      /* 98: Reserved                  */
    0,                                      /* 99: Reserved                  */
    0,                                      /* 100: Reserved                 */
    0,                                      /* 101: Reserved                 */
    0,                                      /* 102: Reserved                 */
    0,                                      /* 103: Reserved                 */
    0,                                      /* 104: Reserved                 */
    0,                                      /* 105: Reserved                 */
    0,                                      /* 106: Reserved                 */
    0,                                      /* 107: Reserved                 */
    IntDefaultHandler,                      /* 108: Timer 5 subtimer A       */
    IntDefaultHandler,                      /* 109: Timer 5 subtimer B       */
    IntDefaultHandler,                      /* 110: Wide Timer 0 subtimer A  */
    IntDefaultHandler,                      /* 111: Wide Timer 0 subtimer B  */
    IntDefaultHandler,                      /* 112: Wide Timer 1 subtimer A  */
    IntDefaultHandler,                      /* 113: Wide Timer 1 subtimer B  */
    IntDefaultHandler,                      /* 114: Wide Timer 2 subtimer A  */
    IntDefaultHandler,                      /* 115: Wide Timer 2 subtimer B  */
    IntDefaultHandler,                      /* 116: Wide Timer 3 subtimer A  */
    IntDefaultHandler,                      /* 117: Wide Timer 3 subtimer B  */
    IntDefaultHandler,                      /* 118: Wide Timer 4 subtimer A  */
    IntDefaultHandler,                      /* 119: Wide Timer 4 subtimer B  */
    IntDefaultHandler,                      /* 120: Wide Timer 5 subtimer A  */
    IntDefaultHandler,                      /* 121: Wide Timer 5 subtimer B  */
    IntDefaultHandler,                      /* 122: FPU                      */
    0,                                      /* 123: Reserved                 */
    0,                                      /* 124: Reserved                 */
    IntDefaultHandler,                      /* 125: I2C4 Master and Slave    */
    IntDefaultHandler,                      /* 126: I2C5 Master and Slave    */
    IntDefaultHandler,                      /* 127: GPIO Port M              */
    IntDefaultHandler,                      /* 128: GPIO Port N              */
    IntDefaultHandler,                      /* 129: Quadrature Encoder 2     */
    0,                                      /* 130: Reserved                 */
    0,                                      /* 131: Reserved                 */
    IntDefaultHandler,                      /* 132: GPIO Port P (Summary)    */
    IntDefaultHandler,                      /* 133: GPIO Port P1             */
    IntDefaultHandler,                      /* 134: GPIO Port P2             */
    IntDefaultHandler,                      /* 135: GPIO Port P3             */
    IntDefaultHandler,                      /* 136: GPIO Port P4             */
    IntDefaultHandler,                      /* 137: GPIO Port P5             */
    IntDefaultHandler,                      /* 138: GPIO Port P6             */
    IntDefaultHandler,                      /* 139: GPIO Port P7             */
    IntDefaultHandler,                      /* 140: GPIO Port Q (Summary)    */
    IntDefaultHandler,                      /* 141: GPIO Port Q1             */
    IntDefaultHandler,                      /* 142: GPIO Port Q2             */
    IntDefaultHandler,                      /* 143: GPIO Port Q3             */
    IntDefaultHandler,                      /* 144: GPIO Port Q4             */
    IntDefaultHandler,                      /* 145: GPIO Port Q5             */
    IntDefaultHandler,                      /* 146: GPIO Port Q6             */
    IntDefaultHandler,                      /* 147: GPIO Port Q7             */
    IntDefaultHandler,                      /* 148: GPIO Port R              */
    IntDefaultHandler,                      /* 149: GPIO Port S              */
    IntDefaultHandler,                      /* 150: PWM 1 Generator 0        */
    IntDefaultHandler,                      /* 151: PWM 1 Generator 1        */
    IntDefaultHandler,                      /* 152: PWM 1 Generator 2        */
    IntDefaultHandler,                      /* 153: PWM 1 Generator 3        */
    IntDefaultHandler                       /* 154: PWM 1 Fault              */
};

void ResetISR(void) {
  /* Enable the Cortex-M4 FPU before entering C runtime startup */
  NVIC_CPAC_R =
      (NVIC_CPAC_R & ~(NVIC_CPAC_CP10_M | NVIC_CPAC_CP11_M)) |
      (NVIC_CPAC_CP10_FULL | NVIC_CPAC_CP11_FULL);

  __iar_program_start();
}

static void NmiSR(void) {
  while (1) {
  }
}

static void FaultISR(void) {
  while (1) {
  }
}

static void IntDefaultHandler(void) {
  while (1) {
  }
}
