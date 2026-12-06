package com.zjgsu.czh.bookingservice.service;

import com.zjgsu.czh.bookingservice.client.CourseServiceClient;
import com.zjgsu.czh.bookingservice.client.CourseServiceClient.CourseBookResponse;
import com.zjgsu.czh.bookingservice.client.CourseServiceClient.CourseCheckResponse;
import com.zjgsu.czh.bookingservice.client.UserServiceClient;
import com.zjgsu.czh.bookingservice.client.UserServiceClient.MemberCheckResponse;
import com.zjgsu.czh.bookingservice.config.BookingServiceConfigProperties;
import com.zjgsu.czh.bookingservice.dto.BookingRecordResponse;
import com.zjgsu.czh.bookingservice.dto.BookingResponse;
import com.zjgsu.czh.bookingservice.model.Booking;
import com.zjgsu.czh.bookingservice.messaging.BookingEventPublisher;
import com.zjgsu.czh.bookingservice.repository.BookingRepository;
import feign.FeignException;
import feign.RetryableException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.Spy;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class BookingServiceTest {

    @Mock
    private UserServiceClient userServiceClient;

    @Mock
    private CourseServiceClient courseServiceClient;

    @Mock
    private BookingRepository bookingRepository;

    @Spy
    private BookingServiceConfigProperties configProperties =
            new BookingServiceConfigProperties();

    @Mock
    private BookingEventPublisher eventPublisher;

    @InjectMocks
    private BookingService bookingService;

    @Test
    void bookCourse_shouldReturnSuccessAndPersistBooking() {
        mockSuccessfulChecks();
        when(courseServiceClient.bookCourse(1L)).thenReturn(
                new CourseBookResponse(
                        "SUCCESS",
                        1L,
                        6,
                        "course-1:8082"));
        when(bookingRepository.save(any(Booking.class)))
                .thenAnswer(invocation -> {
                    Booking booking = invocation.getArgument(0);
                    booking.setId(100L);
                    return booking;
                });

        BookingResponse response =
                bookingService.bookCourse(1L, 1L);

        assertEquals("SUCCESS", response.status());
        assertEquals(100L, response.bookingId());
        assertEquals(6, response.bookedCount());
        assertEquals(
                "user-1:8081",
                response.memberInstanceId());
        assertEquals(
                "course-1:8082",
                response.courseCheckInstanceId());
        assertEquals(
                "course-1:8082",
                response.courseInstanceId());
        assertNotNull(response.createdAt());

        verify(courseServiceClient).bookCourse(1L);
        verify(eventPublisher).publishBookingCreated(any(Booking.class));

        ArgumentCaptor<Booking> captor =
                ArgumentCaptor.forClass(Booking.class);
        verify(bookingRepository).save(captor.capture());
        Booking saved = captor.getValue();
        assertEquals(1L, saved.getMemberId());
        assertEquals("测试会员", saved.getMemberName());
        assertEquals(1L, saved.getCourseId());
        assertEquals("瑜伽", saved.getCourseName());
        assertEquals(6, saved.getBookedCount());
        assertEquals("SUCCESS", saved.getStatus());
        assertNotNull(saved.getCreatedAt());
    }

    @Test
    void bookCourse_shouldRejectMemberWithoutSessions() {
        when(userServiceClient.checkMember(1L)).thenReturn(
                new MemberCheckResponse(
                        "NO_SESSIONS",
                        1L,
                        "测试会员",
                        0,
                        "user-1:8081"));

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.bookCourse(1L, 1L));

        assertEquals(
                HttpStatus.BAD_REQUEST,
                exception.getStatusCode());

        verifyNoInteractions(courseServiceClient);
        verifyNoInteractions(bookingRepository);
        verifyNoInteractions(eventPublisher);
    }

    @Test
    void bookCourse_shouldRejectFullCourseWithoutWriting() {
        when(userServiceClient.checkMember(1L)).thenReturn(
                new MemberCheckResponse(
                        "OK",
                        1L,
                        "测试会员",
                        10,
                        "user-1:8081"));

        when(courseServiceClient.checkCourse(1L)).thenReturn(
                new CourseCheckResponse(
                        "FULL",
                        1L,
                        "瑜伽",
                        20,
                        20,
                        "course-1:8082"));

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.bookCourse(1L, 1L));

        assertEquals(
                HttpStatus.CONFLICT,
                exception.getStatusCode());

        verify(courseServiceClient, never())
                .bookCourse(anyLong());
        verifyNoInteractions(bookingRepository);
        verifyNoInteractions(eventPublisher);
    }

    @Test
    void bookCourse_shouldReturn503WhenUserServiceIsUnavailable() {
        when(userServiceClient.checkMember(1L))
                .thenThrow(mock(FeignException.class));

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.bookCourse(1L, 1L));

        assertEquals(
                HttpStatus.SERVICE_UNAVAILABLE,
                exception.getStatusCode());

        assertTrue(exception.getReason().contains("预约未执行"));
        verifyNoInteractions(courseServiceClient);
        verifyNoInteractions(bookingRepository);
        verifyNoInteractions(eventPublisher);
    }

    @Test
    void bookCourse_shouldReturn504AndUnknownResultWhenWriteTimesOut() {
        mockSuccessfulChecks();

        when(courseServiceClient.bookCourse(1L))
                .thenThrow(mock(RetryableException.class));

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.bookCourse(1L, 1L));

        assertEquals(
                HttpStatus.GATEWAY_TIMEOUT,
                exception.getStatusCode());

        assertTrue(
                exception.getReason().contains("WRITE_RESULT_UNKNOWN"));

        verifyNoInteractions(bookingRepository);
        verifyNoInteractions(eventPublisher);
    }

    @Test
    void findBooking_shouldReturnStoredRecord() {
        Booking booking = new Booking(
                1L,
                "测试会员",
                1L,
                "瑜伽",
                6,
                "SUCCESS",
                OffsetDateTime.now());
        booking.setId(100L);
        when(bookingRepository.findById(100L))
                .thenReturn(Optional.of(booking));

        BookingRecordResponse record =
                bookingService.findBooking(100L);

        assertEquals(100L, record.bookingId());
        assertEquals(1L, record.memberId());
        assertEquals("测试会员", record.memberName());
        assertEquals(1L, record.courseId());
        assertEquals("瑜伽", record.courseName());
        assertEquals(6, record.bookedCount());
        assertEquals("SUCCESS", record.status());
        assertNotNull(record.createdAt());
    }

    @Test
    void findBooking_shouldReturn404WhenMissing() {
        when(bookingRepository.findById(999L))
                .thenReturn(Optional.empty());

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.findBooking(999L));

        assertEquals(
                HttpStatus.NOT_FOUND,
                exception.getStatusCode());
    }

    @Test
    void listMemberBookings_shouldReturnRecordsInDescOrder() {
        Booking older = new Booking(
                1L,
                "测试会员",
                1L,
                "瑜伽",
                6,
                "SUCCESS",
                OffsetDateTime.now().minusMinutes(1));
        older.setId(100L);

        Booking newer = new Booking(
                1L,
                "测试会员",
                2L,
                "动感单车",
                3,
                "SUCCESS",
                OffsetDateTime.now());
        newer.setId(101L);

        when(bookingRepository.findByMemberIdOrderByCreatedAtDesc(1L))
                .thenReturn(List.of(newer, older));

        List<BookingRecordResponse> records =
                bookingService.listMemberBookings(1L);

        assertEquals(2, records.size());
        assertEquals(101L, records.get(0).bookingId());
        assertEquals(100L, records.get(1).bookingId());
    }

    @Test
    void bookCourse_shouldRejectWhenBookingFeatureDisabled() {
        configProperties.getBooking().setEnabled(false);
        configProperties.getBooking().setMessage("维护中");

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> bookingService.bookCourse(1L, 1L));

        assertEquals(
                HttpStatus.SERVICE_UNAVAILABLE,
                exception.getStatusCode());

        assertTrue(
                exception.getReason().contains("预约功能已关闭"));

        verifyNoInteractions(userServiceClient);
        verifyNoInteractions(courseServiceClient);
        verifyNoInteractions(bookingRepository);
    }

    private void mockSuccessfulChecks() {
        when(userServiceClient.checkMember(1L)).thenReturn(
                new MemberCheckResponse(
                        "OK",
                        1L,
                        "测试会员",
                        10,
                        "user-1:8081"));

        when(courseServiceClient.checkCourse(1L)).thenReturn(
                new CourseCheckResponse(
                        "OK",
                        1L,
                        "瑜伽",
                        20,
                        5,
                        "course-1:8082"));
    }
}
