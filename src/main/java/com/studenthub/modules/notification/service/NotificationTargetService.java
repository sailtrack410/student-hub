package com.studenthub.modules.notification.service;

import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import com.studenthub.modules.notification.mapper.NotificationMapper;
import com.studenthub.modules.notification.controller.dto.NotificationTargetResponse;
import com.studenthub.modules.servicerequest.service.ServiceRequestService;
import com.studenthub.modules.servicerequest.mapper.ServiceRequestMapper;
import com.studenthub.modules.workorder.mapper.WorkOrderMapper;
import com.studenthub.modules.workorder.service.WorkOrderService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

@Service
@RequiredArgsConstructor
public class NotificationTargetService {
 private final NotificationMapper notices;
 private final WorkOrderMapper orders;
 private final ServiceRequestMapper requests;
 private final ServiceRequestService requestService;
 private final WorkOrderService orderService;
 public NotificationTargetResponse resolve(AuthenticatedUser user, Long notificationId) {
  var notice=notices.selectById(notificationId);
  if(notice==null || !user.userId().equals(notice.getRecipientId())) throw new BusinessException(ErrorCode.NOTIFICATION_NOT_FOUND);
  var id=notice.getRelatedId();var type=notice.getRelatedType();
  if(id==null || type==null) return new NotificationTargetResponse("NONE",null);
  if("SERVICE_REQUEST".equals(type)) {
   requestService.detail(user,id);
   return new NotificationTargetResponse(type,id);
  }
  if("WORK_ORDER".equals(type)) {
   var order=orders.selectById(id);
   if(order==null || !user.campusId().equals(order.getCampusId())) throw new BusinessException(ErrorCode.NOT_FOUND,"关联工单不存在");
   var request=requests.selectById(order.getRequestId());
   if(request!=null && user.userId().equals(request.getRequesterId())) {
    requestService.detail(user,request.getId());
    return new NotificationTargetResponse("SERVICE_REQUEST",request.getId());
   }
   orderService.detailForWorker(user,id);
   return new NotificationTargetResponse(type,id);
  }
  if("COMMUNITY_POST".equals(type) || "COMMUNITY_USER".equals(type)) return new NotificationTargetResponse(type,id);
  return new NotificationTargetResponse("NONE",null);
 }
}
