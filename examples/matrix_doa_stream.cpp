#include <cmath>
#include <cstdint>
#include <iostream>
#include <vector>

#include "cpp/driver/direction_of_arrival.h"
#include "cpp/driver/matrix_driver.h"
#include "cpp/driver/matrixio_bus.h"
#include "cpp/driver/microphone_array.h"

namespace hal = matrix_hal;

int main() {
  hal::MatrixIOBus bus;
  if (!bus.Init()) return 1;
  hal::MicrophoneArray mics(false);
  static_cast<hal::MatrixDriver &>(mics).Setup(&bus);
  hal::DirectionOfArrival doa(mics);
  doa.Init();
  constexpr size_t frames = 512;
  constexpr size_t channels = 8;
  std::vector<int16_t> block(frames * channels);
  while (std::cin.read(reinterpret_cast<char *>(block.data()), block.size() * sizeof(int16_t))) {
    double energy = 0;
    for (size_t sample = 0; sample < frames; ++sample) {
      for (size_t channel = 0; channel < channels; ++channel) {
        const int16_t value = block[sample * channels + channel];
        mics.At(sample, channel) = value;
        energy += static_cast<double>(value) * value;
      }
    }
    doa.Calculate();
    const double angle = doa.GetAzimutalAngle() * 180.0 / M_PI;
    const int nearest = doa.GetNearestMicrophone();
    const double rms = std::sqrt(energy / (frames * channels));
    if (std::isfinite(angle) && nearest >= 0 && nearest < 8)
      std::cout << angle << ' ' << nearest << ' ' << rms << std::endl;
  }
  return 0;
}
