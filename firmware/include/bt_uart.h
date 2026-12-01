#ifndef BT_UART_H_
#define BT_UART_H_

#include <stdbool.h>
#include <stdint.h>

#define RX_BUF_SIZE  128U                 /* Must be a power of 2 */
#define RX_BUF_MASK  (RX_BUF_SIZE - 1U)   /* 127 (0x7F)           */

static volatile char     rx_buf[RX_BUF_SIZE];
static volatile uint32_t rx_head = 0;     /* Written ONLY by ISR    */
static volatile uint32_t rx_tail = 0;     /* Written ONLY by main() */
static volatile uint32_t lines_pushed = 0;/* Incremented ONLY by ISR    */
static volatile uint32_t lines_popped = 0;/* Incremented ONLY by main() */

/**
 * @brief Initialize UART1 on PB0 (U1Rx) and PB1 (U1Tx) at 9600 baud, 8N1,
 *        and enable UART1 RX + RX-timeout interrupts in NVIC.
 */
void BT_Init(void);

/**
 * @brief Transmit a null-terminated ASCII string followed by '\n'.
 * @param line Null-terminated message WITHOUT trailing newline
 *             (e.g., "ACK:LAMP:1" -> transmits "ACK:LAMP:1\n").
 */
void BT_SendLine(const char *line);

/**
 * @brief Non-blocking check for whether a complete '\n'-terminated command
 *        line is waiting in the RX buffer.
 * @return true if at least one full line is ready to read.
 */
bool BT_HasLine(void);

/**
 * @brief Pop the oldest complete command line from the RX buffer.
 *        Strips trailing '\r' and '\n' and guarantees null termination.
 * @param out_buf  Destination buffer provided by caller.
 * @param max_len  Size of out_buf in bytes (recommended: BT_LINE_MAX_LEN).
 * @return true if a line was copied into out_buf; false if no line was ready.
 */
bool BT_ReadLine(char *out_buf, uint32_t max_len);

/**
 * @brief UART1 ISR handler (link this exact name in tm4c123gh6pm_startup_ccs.c).
 *        Drains the hardware RX FIFO into a software ring/line buffer.
 */
void UART1_Handler(void);

#endif /* BT_UART_H_ */