#include "protocol.h"
#include "bt_uart.h"
#include "gpio_io.h"
#include "temp_timer.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>


static SystemState_t system_state;

static void SendTemp(int16_t temp_tenths_c);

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
    Relay_SetLamp(true);
  } else if (strcmp(line, "LAMP:0") == 0) {
    system_state.lamp_on = false;
    Relay_SetLamp(false);
  } else if (strcmp(line, "PLUG:1") == 0) {
    system_state.plug_on = true;
    Relay_SetPlug(true);
  } else if (strcmp(line, "PLUG:0") == 0) {
    system_state.plug_on = false;
    Relay_SetPlug(false);
  } else if (strncmp(line, "LIMIT:", 6U) == 0) {
    const char *num_str = line + 6;
    if ((*num_str != '-') && ((*num_str < '0') || (*num_str > '9'))) {
      return;
    }
    char *endptr = NULL;
    long parsed = strtol(num_str, &endptr, 10);
    if ((endptr == num_str) || (*endptr != '\0') ||
        (parsed < -1000L) || (parsed > 1000L)) {
      return;
    }
    system_state.temp_limit_c = (int16_t)parsed;

    char ack[BT_LINE_MAX_LEN + 4U];
    snprintf(ack, sizeof(ack), "ACK:%s", line);
    BT_SendLine(ack);

    bool new_alarm =
        ((int32_t)system_state.temp_tenths_c >
         (int32_t)system_state.temp_limit_c * 10);
    if (new_alarm != system_state.alarm_active) {
      system_state.alarm_active = new_alarm;
      BT_SendLine(new_alarm ? "ALARM:1" : "ALARM:0");
    }
    return;
  } else if (strcmp(line, "STATUS?") == 0) {
    Protocol_SendStatus();
    return;
  } else {
    return;
  }

  char ack[BT_LINE_MAX_LEN + 4U];
  snprintf(ack, sizeof(ack), "ACK:%s", line);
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
  system_state.temp_tenths_c = temp_tenths_c;
  SendTemp(temp_tenths_c);

  bool new_alarm =
      ((int32_t)temp_tenths_c > (int32_t)system_state.temp_limit_c * 10);
  if (new_alarm != system_state.alarm_active) {
    system_state.alarm_active = new_alarm;
    BT_SendLine(new_alarm ? "ALARM:1" : "ALARM:0");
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