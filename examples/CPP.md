# Optional MATRIX HAL examples

These helpers use the MATRIX Creator HAL. Set HAL_INCLUDE to the directory containing cpp/driver and HAL_LIB to the directory containing libmatrix_creator_hal.so.

~~~bash
c++ -std=c++17 -O2 -pthread -I"$HAL_INCLUDE" examples/matrix_doa_stream.cpp \
  -L"$HAL_LIB" -Wl,-rpath,"$HAL_LIB" -lmatrix_creator_hal -o matrix-doa
c++ -std=c++17 -O2 -pthread -I"$HAL_INCLUDE" examples/matrix_led_engine.cpp \
  -L"$HAL_LIB" -Wl,-rpath,"$HAL_LIB" -lmatrix_creator_hal -o matrix-led
~~~

The direction-of-arrival stream uses the microphone array. The LED renderer takes whitespace-separated state, angle, width and offset on standard input and clears the ring on EOF. Run either helper with other apps using its peripheral stopped.

~~~bash
{ printf 'listening 0 1 0\n'; sleep 3; } | ./matrix-led
~~~
