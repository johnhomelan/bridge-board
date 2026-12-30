# Firmware for the Pico 2 on the bridgeboard. Set PICO_SDK_PATH, then:
#   cmake -S full/pico -B build/pico && cmake --build build/pico
# and copy build/pico/bridge_hdmi.uf2 to the Pico with BOOTSEL held down.
cmake_minimum_required(VERSION 3.13)
set(PICO_BOARD pico2 CACHE STRING "")
include($ENV{PICO_SDK_PATH}/external/pico_sdk_import.cmake)
project(bridge_hdmi C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()
add_executable(bridge_hdmi main.c vga_core.c)
pico_generate_pio_header(bridge_hdmi ${CMAKE_CURRENT_LIST_DIR}/link.pio)
target_compile_options(bridge_hdmi PRIVATE -O3 -Wall)
target_link_libraries(bridge_hdmi pico_stdlib pico_multicore hardware_pio hardware_dma hardware_clocks hardware_pll hardware_vreg)
pico_set_binary_type(bridge_hdmi copy_to_ram)
pico_enable_stdio_uart(bridge_hdmi 0)
pico_enable_stdio_usb(bridge_hdmi 0)
pico_add_extra_outputs(bridge_hdmi)
