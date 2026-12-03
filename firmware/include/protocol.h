#ifndef PROTOCOL_H_
#define PROTOCOL_H_

#include <stdbool.h>
#include <stdint.h>

#define DEFAULT_TEMP_LIMIT_C 40

/**
 * @brief Snapshot of the entire home-appliance system state.
 */
typedef struct {
    bool    lamp_on;          /* Current lamp relay state                 */
    bool    plug_on;          /* Current plug relay state                 */
    bool    door_open;        /* Current debounced door state             */
    int16_t temp_tenths_c;    /* Latest temperature in 0.1 C (e.g., 275)  */
    int16_t temp_limit_c;     /* Whole-number alarm limit in C            */
    bool    alarm_active;     /* true when temp_tenths_c > limit * 10     */
} SystemState_t;

static void SendTemp(int16_t temp_tenths_c);
/**
 * @brief Initialize system state with safe boot defaults:
 *        relays OFF, alarm OFF, limit = DEFAULT_TEMP_LIMIT_C,
 *        and sync initial door state from Door_IsOpen().
 */
void Protocol_Init(void);

/**
 * @brief Parse and execute one incoming command line from the app:
 *        - "LAMP:1" / "LAMP:0"  -> calls Relay_SetLamp(), sends "ACK:LAMP:x"
 *        - "PLUG:1" / "PLUG:0"  -> calls Relay_SetPlug(), sends "ACK:PLUG:x"
 *        - "LIMIT:<int>"        -> updates limit, sends "ACK:LIMIT:<int>",
 *                                  and re-evaluates ALARM immediately
 *        - "STATUS?"            -> calls Protocol_SendStatus()
 *        Ignores malformed/empty lines safely without crashing.
 * @param line Null-terminated ASCII command with no '\r' or '\n'.
 */
void Protocol_ProcessCommand(const char *line);

/**
 * @brief Handle a new 1-second temperature measurement:
 *        - Updates stored temperature
 *        - Sends "TEMP:<whole>.<tenth>" (e.g., "TEMP:27.5")
 *        - Evaluates temp > limit and sends "ALARM:1" or "ALARM:0" on state change
 * @param temp_tenths_c Latest reading from Temp_ReadTenthsC().
 */
void Protocol_OnTempSample(int16_t temp_tenths_c);

/**
 * @brief Handle a confirmed door open/close transition:
 *        - Updates stored door state
 *        - Sends "DOOR:OPEN" or "DOOR:CLOSED"
 * @param is_open true if door just opened, false if it just closed.
 */
void Protocol_OnDoorChange(bool is_open);

/**
 * @brief Transmit the full system snapshot in response to "STATUS?":
 *        LAMP:x, PLUG:x, DOOR:OPEN|CLOSED, TEMP:xx.x, ALARM:x.
 */
void Protocol_SendStatus(void);

/**
 * @brief Read-only access to the current state (helpful for unit tests/debugging).
 */
const SystemState_t *Protocol_GetState(void);

#endif /* PROTOCOL_H_ */