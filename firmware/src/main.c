#include <stdint.h>
#include "bt_uart.h"
#include "gpio_io.h"
#include "protocol.h"
#include "temp_timer.h"

int main(void) {
  char rx_line[BT_LINE_MAX_LEN];
  bool door_open = false;

  //System Initializations
  GPIO_IO_Init();   
  TempTimer_Init(); 
  BT_Init();       
  Protocol_Init();
  
  

  while (1) {
    //Handle all complete incoming Bluetooth command lines
    while (BT_HasLine()) {
      if (BT_ReadLine(rx_line, sizeof(rx_line))) {
        Protocol_ProcessCommand(rx_line);
      }
    }

    //Poll and debounce magnetic door switch
    if (Door_PollEvent(Timer_Millis(), &door_open)) {
      Protocol_OnDoorChange(door_open);
    }

    //Read and report room temperature once per second
    if (Timer_Consume1sFlag()) {
      int16_t temp_tenths_c = Temp_ReadTenthsC();
      Protocol_OnTempSample(temp_tenths_c);
    }
  }
}
