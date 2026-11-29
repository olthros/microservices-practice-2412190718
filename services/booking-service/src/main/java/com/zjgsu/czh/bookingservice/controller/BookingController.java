package com.zjgsu.czh.bookingservice.controller;

import com.zjgsu.czh.bookingservice.dto.BookingRecordResponse;
import com.zjgsu.czh.bookingservice.dto.BookingResponse;
import com.zjgsu.czh.bookingservice.service.BookingService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/book")
public class BookingController {

    private final BookingService bookingService;

    public BookingController(BookingService bookingService) {
        this.bookingService = bookingService;
    }

    @PostMapping
    public BookingResponse book(@RequestParam Long memberId,
                                @RequestParam Long courseId) {
        return bookingService.bookCourse(memberId, courseId);
    }

    @GetMapping("/{bookingId}")
    public BookingRecordResponse getBooking(
            @PathVariable Long bookingId) {
        return bookingService.findBooking(bookingId);
    }

    @GetMapping("/member/{memberId}")
    public List<BookingRecordResponse> listMemberBookings(
            @PathVariable Long memberId) {
        return bookingService.listMemberBookings(memberId);
    }
}
