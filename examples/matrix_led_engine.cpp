#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>

#include "cpp/driver/everloop.h"
#include "cpp/driver/everloop_image.h"
#include "cpp/driver/matrixio_bus.h"

namespace hal = matrix_hal;
using Clock = std::chrono::steady_clock;

struct State {
  std::string name = "idle";
  double angle = 0;
  int width = 1;
  double offset = 0;
  Clock::time_point changed = Clock::now();
};

static int wrap(int value, int count) {
  value %= count;
  return value < 0 ? value + count : value;
}

static void clear(hal::EverloopImage &image) {
  for (auto &led : image.leds) led = hal::LedValue{};
}

static void rgb(hal::LedValue &led, int red, int green, int blue, double scale = 1.0) {
  led.red = std::clamp(static_cast<int>(std::lround(red * scale)), 0, 255);
  led.green = std::clamp(static_cast<int>(std::lround(green * scale)), 0, 255);
  led.blue = std::clamp(static_cast<int>(std::lround(blue * scale)), 0, 255);
  led.white = 0;
}

static int center_for(double angle, double offset, int count) {
  return wrap(static_cast<int>(std::lround((angle + offset) * count / 360.0)), count);
}

static void listening_background(hal::LedValue &led, double level) {
  rgb(led, 0, 18, 76, 0.38 * level);
}

static void listening_marker(hal::LedValue &led, double level) {
  rgb(led, 0, 103, 22, 0.72 * level);
}

static void draw_speech_marker(const State &state, hal::EverloopImage &image, double elapsed, double level) {
  const int count = static_cast<int>(image.leds.size());
  const double angle = state.width > 0 ? state.angle : 55.0 * elapsed;
  const double center = (angle + state.offset) * count / 360.0;
  for (int i = 0; i < count; ++i) {
    const double distance = std::abs(std::remainder(static_cast<double>(i) - center, count));
    if (distance < 2.5) listening_marker(image.leds[i], level * (1.0 - distance / 3.0));
  }
}

static void render(State &state, hal::EverloopImage &image, double elapsed) {
  clear(image);
  const int count = static_cast<int>(image.leds.size());
  // The service owns state transitions. Closing its input pipe still clears
  // the hardware, but an active render never times itself out to black.
  if (state.name == "idle" || state.name == "off") return;
  if (state.name == "boot") {
    const double progress = std::clamp(state.angle, 0.0, 1.0);
    const double head = std::fmod(elapsed * count / 1.65, count);
    const double tail = 2.0 + progress * (count * 0.80 - 2.0);
    for (int i = 0; i < count; ++i) {
      listening_background(image.leds[i], 1.0);
      const double behind = std::fmod(head - i + count, count);
      if (behind < tail) listening_marker(image.leds[i], std::sqrt(1.0 - behind / tail));
      if (behind > count - 1.0) listening_marker(image.leds[i], behind - count + 1.0);
    }
    return;
  }
  if (state.name == "boot_ready") {
    const double flash = std::max(0.0, 1.0 - elapsed / 0.55);
    for (auto &led : image.leds) rgb(led, 0, 75, 14, flash);
    return;
  }
  if (state.name == "listening" || state.name == "direction_preview") {
    const double fade = std::clamp(elapsed / 0.18, 0.15, 1.0);
    // Keep the direction marker distinct from the dim blue ring.
    for (auto &led : image.leds) listening_background(led, fade);
    if (state.width > 0 || state.name == "listening")
      draw_speech_marker(state, image, elapsed, std::max(fade, 0.40));
    return;
  }
  if (state.name == "ir_capture") {
    const double breathe = 0.58 + 0.32 * (0.5 + 0.5 * std::sin(elapsed * 4.0));
    for (auto &led : image.leds) rgb(led, 0, 14, 4, 0.14);
    const int center = center_for(state.angle, state.offset, count);
    rgb(image.leds[wrap(center - 1, count)], 0, 34, 14, 0.45 * breathe);
    rgb(image.leds[center], 0, 62, 22, breathe);
    rgb(image.leds[wrap(center + 1, count)], 0, 34, 14, 0.45 * breathe);
    return;
  }
  if (state.name == "nfc_place") {
    // The antenna is fixed on the PCB. Voice-direction offsets do not rotate it.
    const int center = center_for(state.angle, 0.0, count);
    const int radius = std::clamp(state.width, 2, count / 4);
    const double breathe = 0.80 + 0.20 * std::sin(elapsed * 2.4);
    for (int delta = -radius; delta <= radius; ++delta) {
      const double intensity = breathe * (1.0 - 0.62 * std::abs(delta) / radius);
      rgb(image.leds[wrap(center + delta, count)], 0, 115, 8, intensity);
    }
    return;
  }
  if (state.name == "thinking" || state.name == "nfc_writing") {
    const int center = wrap(static_cast<int>(elapsed * 12.0), count);
    rgb(image.leds[center], 0, 12, 54, 0.75);
    rgb(image.leds[wrap(center - 1, count)], 0, 8, 42, 0.50);
    rgb(image.leds[wrap(center - 2, count)], 0, 4, 30, 0.25);
    return;
  }
  if (state.name == "speaking") {
    // Calm Alexa-like voice activity: two traveling, smoothly breathing waves.
    for (int i = 0; i < count; ++i) {
      const double wave = 0.5 + 0.5 * std::sin(elapsed * 8.0 + i * 0.72);
      const double counter = 0.5 + 0.5 * std::sin(elapsed * 5.2 - i * 0.43);
      const double level = 0.18 + 0.42 * wave * counter;
      rgb(image.leds[i], 0, 20, 58, level);
    }
    draw_speech_marker(state, image, elapsed, 0.78 + 0.17 * std::sin(elapsed * 4.0));
    return;
  }
  if (state.name == "notification") {
    double level = 0.70;
    if (elapsed < 4.0) level = 0.08 + 0.62 * (0.5 - 0.5 * std::cos(elapsed * 4.0 * M_PI));
    for (auto &led : image.leds) rgb(led, 48, 27, 0, level);
    return;
  }
  if (state.name == "error") {
    const double envelope = std::max(0.12, std::sin(std::clamp(elapsed / 1.45, 0.0, 1.0) * M_PI));
    const double pulse = 0.45 + 0.55 * std::pow(std::sin(elapsed * M_PI * 1.7), 2);
    for (auto &led : image.leds) rgb(led, 60, 0, 0, envelope * pulse);
    return;
  }
  if (state.name == "muted") {
    for (auto &led : image.leds) rgb(led, 42, 0, 0, 0.70);
    return;
  }
  if (state.name == "success" || state.name == "nfc_success") {
    const double level = elapsed < 1.4 ? 0.10 + 0.65 * std::pow(std::sin(elapsed * M_PI * 2.0), 2) : 0.10;
    for (auto &led : image.leds) rgb(led, 0, 42, 5, level);
    return;
  }
  if (state.name == "volume") {
    const int level = std::clamp(static_cast<int>(std::lround(state.angle)), 0, 10);
    const int lit = static_cast<int>(std::lround(level * count / 10.0));
    const int start = center_for(0.0, state.offset, count);
    if (level == 0) rgb(image.leds[start], 12, 0, 0, 0.5);
    for (int i = 0; i < lit; ++i) rgb(image.leds[wrap(start + i, count)], 0, 10, 64, 0.72);
    return;
  }
  if (state.name == "compass") {
    for (auto &led : image.leds) rgb(led, 32, 9, 0, 0.18);
    const int north = center_for(state.angle, state.offset, count);
    rgb(image.leds[north], 48, 0, 0, 0.85);
    rgb(image.leds[wrap(north + count / 2, count)], 0, 5, 48, 0.85);
    return;
  }
  if (state.name == "calibrating") {
    const double progress = std::clamp(state.angle, 0.0, 1.0);
    const int start = center_for(0.0, state.offset, count);
    const int filled = std::clamp(static_cast<int>(std::floor(progress * count)), 0, count);
    for (int i = 0; i < filled; ++i)
      rgb(image.leds[wrap(start + i, count)], 0, 28, 18, 0.45);
    const int guide = wrap(start + std::min(filled, count - 1), count);
    rgb(image.leds[guide], 52, 24, 0, 0.95);
  }
}

static uint32_t approach(uint32_t current, uint32_t target, double alpha) {
  if (current == target) return target;
  const uint32_t rounded = static_cast<uint32_t>(
      std::lround(current + (static_cast<double>(target) - current) * alpha));
  // Integer rounding must never stall a fade at brightness 1, 2, or 3.
  if (current > target) return std::max(target, std::min(current - 1, rounded));
  return std::min(target, std::max(current + 1, rounded));
}

int main() {
  hal::MatrixIOBus bus;
  if (!bus.Init()) {
    std::cerr << "matrix_bus_failed\n";
    return 1;
  }
  hal::Everloop everloop;
  everloop.Setup(&bus);
  hal::EverloopImage image(bus.MatrixLeds());
  hal::EverloopImage target(bus.MatrixLeds());
  if (image.leds.empty()) return 2;

  State state;
  std::mutex state_mutex;
  std::atomic<bool> running{true};
  std::thread input([&]() {
    std::string line;
    while (std::getline(std::cin, line)) {
      std::istringstream stream(line);
      State next;
      stream >> next.name >> next.angle >> next.width >> next.offset;
      next.changed = Clock::now();
      {
        std::lock_guard<std::mutex> lock(state_mutex);
        if (next.name == state.name &&
            (next.name == "listening" || next.name == "compass" || next.name == "boot" ||
             next.name == "notification" || next.name == "muted" ||
             next.name == "ir_capture")) {
          next.changed = state.changed;
        }
        state = next;
      }
    }
    running = false;
  });

  double boot_progress = 0.0;
  while (running) {
    State snapshot;
    {
      std::lock_guard<std::mutex> lock(state_mutex);
      snapshot = state;
    }
    const double elapsed = std::chrono::duration<double>(Clock::now() - snapshot.changed).count();
    if (snapshot.name == "boot") {
      boot_progress += (snapshot.angle - boot_progress) * 0.045;
      snapshot.angle = boot_progress;
    } else {
      boot_progress = 0.0;
    }
    render(snapshot, target, elapsed);
    for (size_t i = 0; i < image.leds.size(); ++i) {
      const bool boot = snapshot.name == "boot" || snapshot.name == "boot_ready";
      const double alpha = boot ? 0.65 : snapshot.name == "listening" ? 0.45 : 0.20;
      image.leds[i].red = approach(image.leds[i].red, target.leds[i].red, alpha);
      image.leds[i].green = approach(image.leds[i].green, target.leds[i].green, alpha);
      image.leds[i].blue = approach(image.leds[i].blue, target.leds[i].blue, alpha);
      image.leds[i].white = 0;
    }
    everloop.Write(&image);
    const bool boot = snapshot.name == "boot" || snapshot.name == "boot_ready";
    std::this_thread::sleep_for(std::chrono::milliseconds(boot ? 25 : 50));
  }
  clear(image);
  everloop.Write(&image);
  input.join();
  return 0;
}
