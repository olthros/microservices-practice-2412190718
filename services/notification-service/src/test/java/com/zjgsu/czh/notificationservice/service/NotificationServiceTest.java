package com.zjgsu.czh.notificationservice.service;

import com.zjgsu.czh.messaging.BookingCreatedEvent;
import com.zjgsu.czh.notificationservice.model.Notification;
import com.zjgsu.czh.notificationservice.repository.NotificationRepository;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

import java.time.OffsetDateTime;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class NotificationServiceTest {

    @Mock
    private NotificationRepository notificationRepository;

    @InjectMocks
    private NotificationService notificationService;

    private BookingCreatedEvent event() {
        return new BookingCreatedEvent(
                "evt-001",
                "BookingCreated",
                OffsetDateTime.now(),
                100L,
                1L,
                "测试会员",
                2L,
                "瑜伽入门",
                6);
    }

    @Test
    void handleBookingCreated_shouldPersistNotification() {
        when(notificationRepository.existsByEventId("evt-001"))
                .thenReturn(false);
        when(notificationRepository.save(any(Notification.class)))
                .thenAnswer(invocation -> {
                    Notification notification = invocation.getArgument(0);
                    notification.setId(7L);
                    return notification;
                });

        notificationService.handleBookingCreated(event());

        ArgumentCaptor<Notification> captor =
                ArgumentCaptor.forClass(Notification.class);
        verify(notificationRepository).save(captor.capture());

        Notification saved = captor.getValue();
        assertEquals("evt-001", saved.getEventId());
        assertEquals(100L, saved.getBookingId());
        assertEquals(1L, saved.getMemberId());
        assertEquals("测试会员", saved.getMemberName());
        assertEquals(2L, saved.getCourseId());
        assertEquals("瑜伽入门", saved.getCourseName());
        assertEquals(6, saved.getBookedCount());
        assertEquals("SENT", saved.getStatus());
        assertTrue(saved.getMessage().contains("瑜伽入门"));
        assertTrue(saved.getMessage().contains("预约号 100"));
    }

    @Test
    void handleBookingCreated_shouldIgnoreDuplicateEvent() {
        when(notificationRepository.existsByEventId("evt-001"))
                .thenReturn(true);

        notificationService.handleBookingCreated(event());

        verify(notificationRepository, never()).save(any(Notification.class));
    }

    @Test
    void handleBookingCreated_shouldRejectEventWithoutEventId() {
        BookingCreatedEvent invalid = new BookingCreatedEvent(
                null, "BookingCreated", OffsetDateTime.now(),
                100L, 1L, "测试会员", 2L, "瑜伽入门", 6);

        assertThrows(IllegalArgumentException.class,
                () -> notificationService.handleBookingCreated(invalid));

        verifyNoInteractions(notificationRepository);
    }

    @Test
    void findNotification_shouldReturn404WhenMissing() {
        when(notificationRepository.findById(999L))
                .thenReturn(Optional.empty());

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> notificationService.findNotification(999L));

        assertEquals(HttpStatus.NOT_FOUND, exception.getStatusCode());
    }
}
