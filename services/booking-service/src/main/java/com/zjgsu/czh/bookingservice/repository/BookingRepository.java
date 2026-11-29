package com.zjgsu.czh.bookingservice.repository;

import com.zjgsu.czh.bookingservice.model.Booking;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface BookingRepository extends JpaRepository<Booking, Long> {

    List<Booking> findByMemberIdOrderByCreatedAtDesc(Long memberId);
}
