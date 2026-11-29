package com.zjgsu.czh.bookingservice.dto;

import java.time.OffsetDateTime;

public record BookingResponse(
        String status,
        Long bookingId,
        Long memberId,
        Long courseId,
        String courseName,
        Integer bookedCount,
        String memberInstanceId,
        String courseCheckInstanceId,
        String courseInstanceId,
        OffsetDateTime createdAt,
        String message) {
}
