package com.zjgsu.czh.notificationservice.dto;

import com.zjgsu.czh.notificationservice.model.Notification;

import java.time.OffsetDateTime;

public record NotificationResponse(
        Long notificationId,
        String eventId,
        Long bookingId,
        Long memberId,
        String memberName,
        Long courseId,
        String courseName,
        Integer bookedCount,
        String status,
        String message,
        OffsetDateTime createdAt) {

    public static NotificationResponse from(Notification notification) {
        return new NotificationResponse(
                notification.getId(),
                notification.getEventId(),
                notification.getBookingId(),
                notification.getMemberId(),
                notification.getMemberName(),
                notification.getCourseId(),
                notification.getCourseName(),
                notification.getBookedCount(),
                notification.getStatus(),
                notification.getMessage(),
                notification.getCreatedAt());
    }
}
