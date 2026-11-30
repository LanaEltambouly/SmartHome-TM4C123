#ifndef TEMP_TIMER_H_
#define TEMP_TIMER_H_

#include <stdbool.h>
#include <stdint.h>

/**
 * @brief Initialize ADC0 (Sample Sequencer 3 on PE3/AIN0) for the LM35
 *        and configure a 1 ms periodic timer interrupt (SysTick or Timer0A).
 */
void TempTimer_Init(void);

/**
 * @brief Sample the LM35 LM35_SAMPLE_COUNT times, average the raw ADC counts,
 *        and convert to tenths of a degree Celsius.
 * @return Temperature in 0.1 C units (e.g., 275 represents 27.5 C).
 */
int16_t Temp_ReadTenthsC(void);

/**
 * @brief Return total milliseconds elapsed since boot.
 *        Used by Member 1 for door debouncing without blocking delays.
 */
uint32_t Timer_Millis(void);

/**
 * @brief Check if 1 full second (TEMP_REPORT_PERIOD_MS) has elapsed.
 *        Automatically clears the internal flag when it returns true.
 * @return true once every second, false otherwise.
 */
bool Timer_Consume1sFlag(void);

/**
 * @brief Timer ISR handler (link this exact name in tm4c123gh6pm_startup_ccs.c).
 *        Increments the 1 ms counter and sets the 1-second flag every 1000 ticks.
 */
void Timer_TickHandler(void);

#endif /* TEMP_TIMER_H_ */