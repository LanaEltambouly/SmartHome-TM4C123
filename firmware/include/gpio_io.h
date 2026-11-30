#ifndef GPIO_IO_H_
#define GPIO_IO_H_

#include <stdbool.h>
#include <stdint.h>

/**
 * @brief Initialize GPIO Port A for the two relays and the door switch.
 *        - PA2 (lamp) and PA3 (plug) configured as digital outputs,
 *          immediately driven to their safe OFF state.
 *        - PA4 (door switch) configured as digital input with internal
 *          pull-up resistor (PUR) enabled.
 *        - Captures initial stable door state so boot does not fire a fake event.
 */
void GPIO_IO_Init(void);

/**
 * @brief Turn the 220V lamp relay ON or OFF (handles RELAY_ACTIVE_LOW internally).
 * @param on true to energize relay (ON), false to de-energize (OFF).
 */
void Relay_SetLamp(bool on);

/**
 * @brief Turn the 220V power plug relay ON or OFF (handles RELAY_ACTIVE_LOW internally).
 * @param on true to energize relay (ON), false to de-energize (OFF).
 */
void Relay_SetPlug(bool on);

/**
 * @brief Return the last commanded state of the lamp relay.
 * @return true if lamp relay is ON, false if OFF.
 */
bool Relay_GetLamp(void);

/**
 * @brief Return the last commanded state of the plug relay.
 * @return true if plug relay is ON, false if OFF.
 */
bool Relay_GetPlug(void);

/**
 * @brief Return the current debounced door state.
 * @return true if door is OPEN, false if CLOSED.
 */
bool Door_IsOpen(void);

/**
 * @brief Non-blocking door polling and software debouncer. Call repeatedly in main().
 * @param now_ms       Current system uptime in milliseconds (from Timer_Millis()).
 * @param is_open_out  Output pointer filled with the new state ONLY if it changed.
 * @return true once per confirmed open/close transition; false otherwise.
 */
bool Door_PollEvent(uint32_t now_ms, bool *is_open_out);

#endif /* GPIO_IO_H_ */