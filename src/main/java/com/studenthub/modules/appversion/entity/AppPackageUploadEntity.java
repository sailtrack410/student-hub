package com.studenthub.modules.appversion.entity;

import com.baomidou.mybatisplus.annotation.IdType;
import com.baomidou.mybatisplus.annotation.TableId;
import com.baomidou.mybatisplus.annotation.TableName;
import com.studenthub.common.persistence.BaseEntity;
import lombok.Data;
import lombok.EqualsAndHashCode;

@Data
@EqualsAndHashCode(callSuper = true)
@TableName("app_package_upload")
public class AppPackageUploadEntity extends BaseEntity {
    @TableId(type = IdType.INPUT)
    private String id;
    private String channel;
    private Long targetVersionId;
    private String fileName;
    private Long fileSize;
    private String objectKey;
    private String ossUploadId;
    private String status;
    private String errorMessage;
    private Long versionId;
}
