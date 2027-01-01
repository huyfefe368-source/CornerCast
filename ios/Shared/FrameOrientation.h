#ifndef FRAME_ORIENTATION_H
#define FRAME_ORIENTATION_H

#include <stdbool.h>

// ReplayKit often uses a portrait buffer even when the foreground UI is landscape.
// The interface orientation describes the inverse of the HUD's display transform.
static inline int FrameOrientation(bool bufferIsWide, int attachment, int interfaceOrientation) {
    int exif = attachment >= 1 && attachment <= 8 ? attachment : 1;
    if (interfaceOrientation < 1 || interfaceOrientation > 4) return exif;

    bool uiIsWide = interfaceOrientation == 3 || interfaceOrientation == 4;
    if (!bufferIsWide && uiIsWide) return interfaceOrientation == 3 ? 6 : 8;
    if (!bufferIsWide && !uiIsWide) return interfaceOrientation == 2 ? 3 : 1;
    if (bufferIsWide && uiIsWide && exif >= 5) return 1;
    return exif;
}

#endif
