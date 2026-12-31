#include <dispatch/dispatch.h>
#include <stdio.h>

// A serial queue runs one block at a time, so these increments do not race.
int main(void) {
    __block int counter = 0;
    dispatch_queue_t queue = dispatch_queue_create("counter", DISPATCH_QUEUE_SERIAL);

    for (int i = 0; i < 1000; ++i) {
        dispatch_async(queue, ^{
            counter++;
        });
        dispatch_sync(queue, ^{
            counter++;
        });
    }

    printf("counter=%d\n", counter);
    return counter == 2000 ? 0 : 1;
}
