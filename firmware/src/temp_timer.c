#include "temp_timer.h"
#include "tm4c123gh6pm.h"

// ---------------------------------------------------------------
// Settings
// ---------------------------------------------------------------
#define SYSTEM_CLOCK_HZ        16000000UL                 // board clock after reset = 16 MHz (UART baud also assumes this)
#define TICKS_PER_MS           (SYSTEM_CLOCK_HZ / 1000UL) // clock cycles in 1 ms = 16000
#define TEMP_REPORT_PERIOD_MS  1000U                      // send temperature every 1000 ms
#define LM35_SAMPLE_COUNT      16U                        // readings averaged to reduce noise
#define ADC_REF_MV             3300U                      // ADC reference voltage = 3.3 V (in mV)
#define ADC_MAX_COUNT          4095U                      // 12-bit ADC: 0 V -> 0, 3.3 V -> 4095
#define PORTE_PIN3             0x08U                      // bit 3 = PE3 (LM35 output pin)

// ---------------------------------------------------------------
// Variables
// "volatile" is needed because the SysTick interrupt changes them
// behind the main loop's back. Without it the compiler may cache
// the old value and never see the change.
// "static" keeps them private to this file.
// ---------------------------------------------------------------
static volatile uint32_t g_millis     = 0;      // total ms since startup
static volatile uint16_t g_msInPeriod = 0;      // ms counted since the last 1 s flag
static volatile bool     g_flag1s     = false;  // true = one second has passed

// ---------------------------------------------------------------
// ADC setup: PE3 (AIN0) -> ADC0, sequencer SS3, one sample per start
// ---------------------------------------------------------------
static void Adc_Init(void)
{
    // Turn on the Port E clock (bit 4). Peripherals are off by default,
    // and writes to an unclocked port are ignored.
    // Use |= (not =) so other ports' clocks stay on.
    SYSCTL_RCGCGPIO_R |= 0x10U;
    while ((SYSCTL_PRGPIO_R & 0x10U) == 0U) { }   // wait until Port E is ready

    // Make PE3 an analog input
    GPIO_PORTE_DIR_R   &= ~PORTE_PIN3;   // input
    GPIO_PORTE_AFSEL_R |=  PORTE_PIN3;   // give the pin to the ADC (alternate function)
    GPIO_PORTE_DEN_R   &= ~PORTE_PIN3;   // digital circuit OFF (must be off for analog)
    GPIO_PORTE_AMSEL_R |=  PORTE_PIN3;   // analog circuit ON

    // Turn on the ADC0 clock (bit 0) and wait until it is ready
    SYSCTL_RCGCADC_R |= 0x01U;
    while ((SYSCTL_PRADC_R & 0x01U) == 0U) { }

    ADC0_PC_R     = 0x01U;      // slow sampling (125 ksps) gives the input time to settle
    ADC0_ACTSS_R &= ~0x08U;     // turn SS3 OFF before changing its settings
    ADC0_EMUX_R  &= ~0xF000U;   // SS3 starts only when code asks (software trigger)
    ADC0_SSMUX3_R = 0U;         // sample input AIN0 = PE3
    ADC0_SSCTL3_R = 0x06U;      // END0 (last sample) | IE0 (set "done" flag)
    ADC0_ACTSS_R |= 0x08U;      // turn SS3 back ON
}

// Take ONE reading. Returns 0..4095 (0 V .. 3.3 V).
static uint16_t Adc_ReadRaw(void)
{
    uint16_t value;

    ADC0_PSSI_R = 0x08U;                           // start a conversion on SS3
    while ((ADC0_RIS_R & 0x08U) == 0U) { }         // wait until done (only microseconds)
    value = (uint16_t)(ADC0_SSFIFO3_R & 0x0FFFU);  // read result, keep the 12 data bits
    ADC0_ISC_R = 0x08U;                            // clear the "done" flag for next time

    return value;
}

// Take 16 readings and return their average.
// Averaging smooths out ADC noise so the temperature does not jump around.
static uint16_t Adc_ReadAveraged(void)
{
    uint32_t sum = 0U;   // 32 bits: 16 x 4095 is too close to the 16-bit limit
    uint8_t  i;

    for (i = 0U; i < LM35_SAMPLE_COUNT; i++)
    {
        sum += Adc_ReadRaw();
    }

    // Adding half the divisor before dividing rounds to the nearest value
    // instead of always rounding down.
    return (uint16_t)((sum + (LM35_SAMPLE_COUNT / 2U)) / LM35_SAMPLE_COUNT);
}

// Convert ADC counts to tenths of a degree C (275 = 27.5 C).
// LM35 gives 10 mV per degree C, so 1 mV = 0.1 C.
// That means: tenths of C = millivolts = counts * 3300 / 4095.
static int16_t Adc_CountsToTenthsC(uint16_t counts)
{
    // Cast to 32 bits first: 4095 * 3300 does not fit in 16 bits.
    // Multiply BEFORE dividing to keep precision.
    uint32_t tenths = ((uint32_t)counts * ADC_REF_MV + (ADC_MAX_COUNT / 2U))
                      / ADC_MAX_COUNT;
    return (int16_t)tenths;
}

// ---------------------------------------------------------------
// Public functions (declared in temp_timer.h)
// ---------------------------------------------------------------

// Call once at startup: sets up the ADC and the 1 ms SysTick timer.
void TempTimer_Init(void)
{
    Adc_Init();

    NVIC_ST_CTRL_R    = 0;                  // stop SysTick while configuring
    NVIC_ST_RELOAD_R  = TICKS_PER_MS - 1U;  // counts 15999..0 = 16000 steps = 1 ms
    NVIC_ST_CURRENT_R = 0;                  // clear the counter
    NVIC_ST_CTRL_R    = 0x07;               // bit0 enable | bit1 interrupt | bit2 use system clock
}

// Milliseconds since startup (Member 1 uses this for debouncing).
uint32_t Timer_Millis(void)
{
    return g_millis;
}

// Runs every 1 ms from the SysTick interrupt. Keep it SHORT:
// no loops, no waiting.
void Timer_TickHandler(void)
{
    g_millis++;
    g_msInPeriod++;

    if (g_msInPeriod >= TEMP_REPORT_PERIOD_MS)
    {
        g_msInPeriod = 0;   // start counting the next second
        g_flag1s = true;    // tell the main loop: one second passed
    }
}

// Returns true ONCE per second, then clears the flag ("consume").
// Never waits, so the main loop keeps running.
bool Timer_Consume1sFlag(void)
{
    if (g_flag1s)
    {
        g_flag1s = false;
        return true;
    }
    return false;
}

// Averaged, converted temperature in tenths of a degree C (275 = 27.5 C).
int16_t Temp_ReadTenthsC(void)
{
    return Adc_CountsToTenthsC(Adc_ReadAveraged());
}