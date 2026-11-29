package com.zjgsu.czh.bookingservice.dto;

import com.zjgsu.czh.bookingservice.model.Booking;

import java.time.OffsetDateTime;

public record BookingRecordResponse(
        Long bookingId,
        Long memberId,
        String memberName,
        Long courseId,
        String courseName,
        Integer bookedCount,
        String status,
        OffsetDateTime createdAt) {

    public static BookingRecordResponse from(Booking booking) {
        return new BookingRecordResponse(
                booking.getId(),
                booking.getMemberId(),
                booking.getMemberName(),
                booking.getCourseId(),
                booking.getCourseName(),
                booking.getBookedCount(),
                booking.getStatus(),
                booking.getCreatedAt());
    }
}
