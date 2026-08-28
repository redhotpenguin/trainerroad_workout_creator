"""
Virtual rider model.

Instantaneous power chases the commanded ERG target through a first-order lag (flywheel +
rider inertia) with a little Gaussian noise; cadence holds near a setpoint with jitter;
speed is derived from power.

IMPORTANT lesson from the macOS prototype: a real trainer reports power whenever the rider
pedals — independent of any FTMS Start/Stop. So the rider defaults to *running* and rides at
a `baseline` wattage until TrainerRoad commands an ERG target. If power sits at 0 (rider not
"running"), TR shows "---" and auto-pauses the workout.

Heart rate is stubbed here and fleshed out in Phase 2.
"""

import random


class Rider:
    def __init__(self, ftp=200, cadence=90, baseline=100, power_tau=1.5, noise_w=4.0):
        self.ftp = ftp
        self.cadence_setpoint = cadence
        self.baseline = float(baseline)     # watts ridden before any ERG target arrives
        self.power_tau = power_tau          # seconds, lag time constant
        self.noise_w = noise_w              # watts, 1-sigma reported-power noise

        # ERG target once TR commands one; None until then (ride at baseline).
        self.commanded_target = None
        self.power = float(baseline)
        self.cadence = cadence
        # A real trainer always reports power when pedalled; Stop/Pause can still coast it down.
        self.running = True

    def set_target_power(self, watts):
        self.commanded_target = max(0.0, float(watts))

    def start(self):
        self.running = True

    def stop(self):
        self.running = False

    def update(self, dt):
        """Advance the model by dt seconds and return current telemetry."""
        if not self.running:
            # Coasting: power bleeds off, cadence falls to zero.
            self.power += (0.0 - self.power) * min(1.0, dt / self.power_tau)
            self.cadence += (0.0 - self.cadence) * min(1.0, dt / 0.8)
        else:
            target = self.baseline if self.commanded_target is None else self.commanded_target
            alpha = min(1.0, dt / self.power_tau)
            self.power += (target - self.power) * alpha
            self.power = max(0.0, self.power + random.gauss(0.0, self.noise_w))
            self.cadence = self.cadence_setpoint + random.gauss(0.0, 1.5)

        return self.telemetry()

    def telemetry(self):
        power_w = int(round(self.power))
        cadence_rpm = max(0.0, self.cadence) if self.running else 0.0
        # Rough speed model: flat-road-ish mapping from power to km/h.
        speed_kmh = 0.0 if power_w <= 0 else 12.0 + 0.06 * power_w
        return {
            "power_w": power_w,
            "cadence_rpm": cadence_rpm,
            "speed_kmh": speed_kmh,
        }
