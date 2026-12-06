package com.zjgsu.czh.notificationservice.messaging;

import com.zjgsu.czh.messaging.BookingCreatedEvent;
import com.zjgsu.czh.notificationservice.config.NotificationServiceConfigProperties;
import com.zjgsu.czh.notificationservice.service.NotificationService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.OffsetDateTime;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;

@ExtendWith(MockitoExtension.class)
class BookingEventConsumerTest {

    @Mock
    private NotificationService notificationService;

    private NotificationServiceConfigProperties configProperties;
    private BookingEventConsumer consumer;

    @BeforeEach
    void setUp() {
        configProperties = new NotificationServiceConfigProperties();
        consumer = new BookingEventConsumer(notificationService, configProperties);
    }

    private BookingCreatedEvent event(String courseName) {
        return new BookingCreatedEvent(
                "evt-001", "BookingCreated", OffsetDateTime.now(),
                100L, 1L, "测试会员", 2L, courseName, 6);
    }

    @Test
    void onBookingCreated_shouldDelegateToNotificationService() {
        BookingCreatedEvent event = event("瑜伽入门");

        consumer.onBookingCreated(event);

        verify(notificationService).handleBookingCreated(event);
    }

    @Test
    void onBookingCreated_shouldThrowForFailPrefixCourse() {
        IllegalStateException exception = assertThrows(
                IllegalStateException.class,
                () -> consumer.onBookingCreated(event("FAIL-演示重试")));

        assertTrue(exception.getMessage().contains("模拟消费失败"));
        verifyNoInteractions(notificationService);
    }

    @Test
    void onBookingCreated_shouldAllowWhenFailPrefixDisabled() {
        configProperties.getMessaging().setFailOnCoursePrefix("");
        BookingCreatedEvent event = event("FAIL-演示重试");

        consumer.onBookingCreated(event);

        verify(notificationService).handleBookingCreated(event);
        assertEquals("", configProperties.getMessaging().getFailOnCoursePrefix());
    }
}
