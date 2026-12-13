#ifndef PULSE_STROKE_H
#define PULSE_STROKE_H

#include <stdint.h>

typedef void (*SingularityPulseBeginCallback)(uint32_t source, void *data);
typedef void (*SingularityPulseMotionCallback)(double dx, double dy, void *data);
typedef void (*SingularityPulseEndCallback)(uint32_t reason, void *data);

int singularity_pulse_stroke_init(SingularityPulseBeginCallback begin,
	SingularityPulseMotionCallback motion, SingularityPulseEndCallback end,
	void *data);
int singularity_pulse_stroke_supported(void);
void singularity_pulse_stroke_configure(int enabled, uint32_t trigger,
	uint32_t sources);

#endif
