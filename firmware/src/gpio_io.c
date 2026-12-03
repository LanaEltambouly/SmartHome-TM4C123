#include "gpio_io.h"
#include "tm4c123gh6pm.h"

/* Flip these between 1 and 0 if your hardware polarity is reversed */
#define RELAY_ACTIVE_LOW   1   /* 1 = LOW turns relay ON, 0 = HIGH turns relay ON */
#define DOOR_OPEN_IS_HIGH  1   /* 1 = HIGH means door open, 0 = LOW means door open */

/* Port A pin masks */
#define PIN_LAMP   0x04u       /* PA2 */
#define PIN_PLUG   0x08u       /* PA3 */
#define PIN_DOOR   0x10u       /* PA4 */
#define ALL_PINS   0x1Cu       /* PA2 | PA3 | PA4 */

static bool     lamp_on     = false;
static bool     plug_on     = false;
/*Memory used by the debouncer to 
  filter out electrical noise when the door switch moves*/
static bool     door_state  = false;
static bool     last_raw    = false;
static uint32_t change_time = 0;

static void set_relay(uint32_t pin, bool on)
{
    bool pin_high = RELAY_ACTIVE_LOW ? !on : on;

    if (pin_high) {
        GPIO_PORTA_DATA_R |= pin;
    } else {
        GPIO_PORTA_DATA_R &= ~pin;
    }
}

static bool read_door(void)
{
    bool pin_high = (GPIO_PORTA_DATA_R & PIN_DOOR) != 0;/*masking out other 7 pins*/
    return DOOR_OPEN_IS_HIGH ? pin_high : !pin_high;
}

void GPIO_IO_Init(void)
{
    SYSCTL_RCGCGPIO_R |= 0x01;               /* 1. Enable Port A clock */
    while ((SYSCTL_PRGPIO_R & 0x01) == 0);   /*    Wait until ready */

    GPIO_PORTA_AMSEL_R &= ~ALL_PINS;         /* 2. Disable analog on PA2-PA4 */
    GPIO_PORTA_AFSEL_R &= ~ALL_PINS;         /*    Disable alternate functions */
    GPIO_PORTA_PCTL_R  &= ~0x000FFF00u;      /*    Configure as plain GPIO */

    GPIO_PORTA_DIR_R |= (PIN_LAMP | PIN_PLUG); /* 3. PA2, PA3 outputs (relays) */
    GPIO_PORTA_DIR_R &= ~PIN_DOOR;             /*    PA4 input (door switch) */

    Relay_SetLamp(false);                    /* 4. Latch relays OFF before DEN */
    Relay_SetPlug(false);

    GPIO_PORTA_PUR_R |= PIN_DOOR;            /* 5. Enable pull-up on PA4 */
    GPIO_PORTA_DEN_R |= ALL_PINS;            /* 6. Enable digital pins PA2-PA4 */

    for (volatile int i = 0; i < 1000; i++); /* Let pull-up settle */
    door_state = read_door();
    last_raw   = door_state;
}

void Relay_SetLamp(bool on) { lamp_on = on; set_relay(PIN_LAMP, on); }
void Relay_SetPlug(bool on) { plug_on = on; set_relay(PIN_PLUG, on); }

bool Relay_GetLamp(void)    { return lamp_on; }
bool Relay_GetPlug(void)    { return plug_on; }
bool Door_IsOpen(void)      { return door_state; }

bool Door_PollEvent(uint32_t now_ms, bool *is_open_out)
{
    bool raw = read_door();

    if (raw != last_raw) {
        last_raw    = raw;           /* Signal changed; restart 30 ms timer */
        change_time = now_ms;
    }

    if (raw != door_state && (now_ms - change_time) >= 30u) {
        door_state = raw;            /* Stable for 30 ms -> accept change */
        if (is_open_out) {
            *is_open_out = door_state;
        }
        return true;
    }

    return false;
}