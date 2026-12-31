#include "myproj/bigashared/bigashared.hpp"
#include "oldcore/version.h"
#include "oldshared/shared.h"

int main() {
    return old_shared() + biga_shared() == 43 + 2 && OLDCORE_VERSION == 7 ? 0 : 1;
}
