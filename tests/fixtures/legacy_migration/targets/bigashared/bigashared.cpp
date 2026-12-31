#include "myproj/bigashared/bigashared.hpp"

#include <fmt/format.h>

int biga_shared() {
    return static_cast<int>(fmt::formatted_size("{}", 10));
}
