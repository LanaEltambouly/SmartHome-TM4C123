#include "protocol.h"
#include "bt_uart.h"
#include "gpio_io.h"
#include "temp_timer.h"
#include <stdlib.h>
#include <string.h>

static SystemState_t system_state;

void Protocol_Init(void) {
  system_state.lamp_on = false;
  system_state.plug_on = false;
  system_state.door_open = Door_IsOpen();
  system_state.temp_limit_c = DEFAULT_TEMP_LIMIT_C;
  system_state.temp_tenths_c = Temp_ReadTenthsC();
  system_state.alarm_active = false;
}

void Protocol_ProcessCommand(const char *line) {
  if (line == NULL) {
    return;
  }
  if (strcmp(line, "LAMP:1") == 0) {
    system_state.lamp_on = true;
    Relay_SetLamp(false);
  } else if (strcmp(line, "LAMP:0") == 0) {
    system_state.lamp_on = false;
    Relay_SetLamp(true);
  } else if (strcmp(line, "PLUG:1") == 0) {
    system_state.plug_on = true;
    Relay_SetPlug(false);
  } else if (strcmp(line, "PLUG:0") == 0) {
    system_state.lamp_on = false;
    Relay_SetPlug(true);
  } else if (strncmp(line, "LIMIT:", 6U) == 0) {
    char limit[4];
    strcpy(limit, line + 6);
    int i = atoi(limit);
    system_state.temp_limit_c = i;
    if (system_state.temp_tenths_c > system_state.temp_limit_c * 10)
      system_state.alarm_active = 1;
    else
      system_state.alarm_active = 0;
  } else if (strcmp(line, "STATUS?") == 0) {
    Protocol_SendStatus();
    return;
  } else {
    printf("Invalid Command");
    return;
  }

  char ack[20] = "ACK:";
  strcat(ack, line);
  BT_SendLine(ack);
}

static void SendTemp(int16_t temp_tenths_c){
  char temp[16];
  int16_t whole = temp_tenths_c / 10;
  int16_t tenth = temp_tenths_c % 10;
  if (tenth < 0) {
    tenth = -tenth;
  }

  snprintf(temp, sizeof(temp), "TEMP:%d.%d", (int)whole, (int)tenth);
  BT_SendLine(temp);
}

void Protocol_OnTempSample(int16_t temp_tenths_c) {
  SendTemp(temp_tenths_c);

  if (temp_tenths_c > system_state.temp_limit_c * 10) {
    system_state.alarm_active = true;
    BT_SendLine("ALARM:1");
  } else {
    system_state.alarm_active = false;
    BT_SendLine("ALARM:0");
  }
}

void Protocol_OnDoorChange(bool is_open) {
  system_state.door_open = is_open;
  if (is_open) {
    BT_SendLine("DOOR:OPEN");
  } else
    BT_SendLine("DOOR:CLOSED");
}

void Protocol_SendStatus(void) {
  BT_SendLine(system_state.lamp_on ? "LAMP:1" : "LAMP:0");
  BT_SendLine(system_state.plug_on ? "PLUG:1" : "PLUG:0");
  BT_SendLine(system_state.door_open ? "DOOR:OPEN" : "DOOR:CLOSED");
  SendTemp(system_state.temp_tenths_c);
  BT_SendLine(system_state.alarm_active ? "ALARM:1" : "ALARM:0");
}

const SystemState_t *Protocol_GetState(void) { return &system_state; }