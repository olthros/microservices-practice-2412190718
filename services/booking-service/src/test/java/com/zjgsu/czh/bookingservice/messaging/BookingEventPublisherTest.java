package com.zjgsu.czh.bookingservice.messaging;

import com.zjgsu.czh.bookingservice.config.BookingServiceConfigProperties;
import com.zjgsu.czh.bookingservice.model.Booking;
import com.zjgsu.czh.messaging.BookingCreatedEvent;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.amqp.AmqpException;
import org.springframework.amqp.rabbit.core.RabbitTemplate;

import java.time.OffsetDateTime;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;

@ExtendWith(MockitoExtension.class)
class BookingEventPublisherTest {

    @Mock
    private RabbitTemplate rabbitTemplate;

    private BookingEventPublisher publisher;

    @BeforeEach
    void setUp() {
        publisher = new BookingEventPublisher(
                rabbitTemplate, new BookingServiceConfigProperties());
    }

    @Test
    void publishBookingCreated_shouldSendEventWithExpectedPayload() {
        Booking booking = new Booking(
                1L, "测试会员", 2L, "瑜伽入门", 6, "SUCCESS",
                OffsetDateTime.now());
        booking.setId(100L);

        publisher.publishBookingCreated(booking);

        ArgumentCaptor<BookingCreatedEvent> captor =
                ArgumentCaptor.forClass(BookingCreatedEvent.class);
        verify(rabbitTemplate).convertAndSend(
                eq("gym.booking.events"),
                eq("gym.booking.created"),
                captor.capture());

        BookingCreatedEvent event = captor.getValue();
        assertNotNull(event.eventId());
        assertEquals("BookingCreated", event.eventType());
        assertEquals(100L, event.bookingId());
        assertEquals(1L, event.memberId());
        assertEquals("测试会员", event.memberName());
        assertEquals(2L, event.courseId());
        assertEquals("瑜伽入门", event.courseName());
        assertEquals(6, event.bookedCount());
        assertNotNull(event.occurredAt());
    }

    @Test
    void publishBookingCreated_shouldNotThrowWhenBrokerUnavailable() {
        Booking booking = new Booking(
                1L, "测试会员", 2L, "瑜伽入门", 6, "SUCCESS",
                OffsetDateTime.now());
        booking.setId(100L);

        doThrow(new AmqpException("broker down"))
                .when(rabbitTemplate)
                .convertAndSend(anyString(), anyString(), any(Object.class));

        // 发布失败不应影响预约
        assertDoesNotThrow(() -> publisher.publishBookingCreated(booking));
    }
}
