#include "bt_uart.h"
#include "tm4c123gh6pm.h"
#include <stddef.h> //for NULL

#define RX_BUF_SIZE 128U /* Must be a power of 2 */

static volatile char rx_buf[RX_BUF_SIZE];
static volatile uint32_t rx_head = 0;      /* Written ONLY by ISR    */
static volatile uint32_t rx_tail = 0;      /* Written ONLY by main() */
static volatile uint32_t lines_pushed = 0; /* Incremented ONLY by ISR    */
static volatile uint32_t lines_popped = 0; /* Incremented ONLY by main() */
static volatile uint32_t rx_overflow_count = 0;

void BT_Init(void) {
  SYSCTL_RCGCUART_R |= 0x02;  // enable clock for uart 1
  SYSCTL_RCGCGPIO_R |= 0X02; // enable clock for portB
  while ((SYSCTL_PRUART_R & 0x02U) == 0U) {
  }
  while ((SYSCTL_PRGPIO_R & 0x02U) == 0U) {
  }
  GPIO_PORTB_AFSEL_R |= 0x03; // enable pb0 and pb1 for ALternate function not
                              // just a digital pin(NORMAL GPIO)
  GPIO_PORTB_PCTL_R = (GPIO_PORTB_PCTL_R & ~0x000000FFU) |
                      0x00000011U; // that means pb0 connected  to u1rx and pb1
                                   // connected  to u1tx
  GPIO_PORTB_AMSEL_R &= ~0x03U;    // disable the analog signal on these ports
  GPIO_PORTB_DEN_R |= 0x03;        // digital enable for pb0 and pb1
  UART1_CTL_R &= ~0x01; // disable uart first before configure baud rate
  UART1_CC_R = 0x00U;
  UART1_IBRD_R = 104U;  // integar part of baud rate
  UART1_FBRD_R = 11U;   // fraction part
  UART1_LCRH_R = 0x70;  // enable 8 bits for data +1 stop bit +no parity
                        // (8N1)+ENABLE 16 BYTE FIFO INSIDE UART
  UART1_IM_R = 0x50;    // uart interrupt mask that allows interrupt when data
                        // arrives or times out
  NVIC_EN0_R |= (1U << 6); // enable cpu to listen any interrupt from UART1
  UART1_CTL_R = 0x301;     // enable UART1 AGAIN
}
/////////////////////////////////////////
void UART1_Handler(void) {
  while ((UART1_FR_R & 0x10) == 0) {
    // while UART RX FIFO ISN'T EMPTY
    // extract a certain byte from data register fifo
    // 0xFF to just extract data only
    char c = (char)(UART1_DR_R & 0xFF);
    // push this character in our rx buffer
    // check whether it's not full
    uint32_t nexthead = (rx_head + 1) % RX_BUF_SIZE; // update the header pointer
    if (nexthead != rx_tail) {
      // it's not full
      rx_buf[rx_head] = c;
      rx_head = nexthead;

      if (c == '\n') {
        lines_pushed++;
      }
    } else {
      rx_overflow_count++;
    }
  }
  UART1_ICR_R = 0x50; // clear RXIC AND RTIC (interrupt flags are off)
}
bool BT_HasLine(void) {
  uint32_t pushed = lines_pushed;
  uint32_t popped = lines_popped;
  return pushed != popped;
}
/////////////////////////////////////////
void BT_SendLine(const char *line) {
  while (*line != '\0') {
    // wait while tx fifo is full
    while (UART1_FR_R & 0x20) {
    }
    UART1_DR_R =
        *line++; // write this char in fifo and then increments the line pointer
  }
  while (UART1_FR_R & 0x20) {
  } // check again that there is actually a space to write it in fifo
  UART1_DR_R = '\n'; // terminate this sentence
}
///////////////////////////////////////
bool BT_ReadLine(char *out_buf, uint32_t max_len) {
  if ((out_buf == NULL) || (max_len == 0U) || (!BT_HasLine()))
    return false;

  uint32_t idx = 0U;
  uint32_t tail = rx_tail;
  while (tail != rx_head) {
    // while it 's not empty
    char c = rx_buf[tail]; // READ CHAR FROM THE RX BUFF IN OUT BUF
    tail = (tail + 1) % RX_BUF_SIZE;
    rx_tail = tail;

    if (c == '\n') {
      lines_popped++;
      break;
    } else if (c == '\r')
      continue;

    else if (idx < max_len - 1U) {
      out_buf[idx++] = c;
    }
  }
  out_buf[idx] = '\0'; // terminate string
  return true;
}