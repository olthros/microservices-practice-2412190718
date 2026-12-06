package com.zjgsu.czh.notificationservice.repository;

import com.zjgsu.czh.notificationservice.model.Notification;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface NotificationRepository extends JpaRepository<Notification, Long> {

    boolean existsByEventId(String eventId);

    List<Notification> findByMemberIdOrderByCreatedAtDesc(Long memberId);

    List<Notification> findTop50ByOrderByCreatedAtDesc();
}
