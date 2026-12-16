/* esp-ndf blink: toggle a GPIO.
 *
 *   xmake f --board=devkit
 *   xmake                 # app.elf + images
 *   xmake install         # flash
 *   xmake run             # flash + serial monitor
 */
#include "console.h"
#include "gpio.h"
#include "sys.h"

#define BLINK_PIN 2

int main(void)
{
    printf("ndf blink: toggling GPIO %d\n", BLINK_PIN);
    gpio_config(BLINK_PIN, GPIO_OUTPUT);
    for (;;) {
        gpio_toggle(BLINK_PIN);
        delay_ms(500);
    }
}
