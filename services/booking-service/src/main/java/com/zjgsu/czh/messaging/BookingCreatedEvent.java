package com.zjgsu.czh.messaging;

import java.time.OffsetDateTime;

public record BookingCreatedEvent(
        String eventId,
        String eventType,
        OffsetDateTime occurredAt,
        Long bookingId,
        Long memberId,
        String memberName,
        Long courseId,
        String courseName,
        Integer bookedCount) {
}
