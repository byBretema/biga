# cmake -D FILE=<cmake/biga/user_presets/<name>.json> -D BIGA_DIR=<dir> -P user_preset.cmake
# Sets BIGA_DIR in the first configure preset's cacheVariables of a personal
# preset file `biga user-preset` wrote, as its owner would by hand.
cmake_minimum_required(VERSION 3.28)
file(READ "${FILE}" json)
string(JSON json SET "${json}" configurePresets 0 cacheVariables BIGA_DIR "\"${BIGA_DIR}\"")
file(WRITE "${FILE}" "${json}\n")
