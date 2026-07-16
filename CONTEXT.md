# IPM 项目上下文文档

> 本文档从现有代码中提炼事实上的编码规范和架构模式，供新工程师或 AI 协作时参考。
> 分析时间：2026-07-08

---

## 1. 技术栈

### 后端

| 类别 | 技术 | 版本 | 说明 |
|------|------|------|------|
| 语言 | Java | 1.8 (source/target) | maven-compiler-plugin 配置 |
| 框架 | Spring Boot | 2.7.17 | 父框架 plm-framework 2.8.0-SNAPSHOT |
| 微服务 | Spring Cloud | 2021.0.9 | Eureka + OpenFeign + Bootstrap |
| ORM | MyBatis-Plus | via hulk-framework | XML Mapper + @Mapper 接口 |
| 数据库 | MySQL | 8.0.21 | |
| 缓存 | Redis (Redisson) | 2.7.0 | plm-framework-cache 封装 |
| 对象映射 | MapStruct | 1.5.5.Final | 部分模块使用 |
| 属性拷贝 | Hutool BeanUtil / PropertyCopyUtils | | 框架工具类 |
| 序列化 | Fastjson (Alibaba) | | 主要 JSON 库 |
| 序列化 | Jackson | 2.13.5 | 次要，部分场景 |
| API 文档 | Springfox Swagger | 2.9.2 | @Api + @ApiOperation |
| Excel | EasyExcel | 2.2.6 | 导入导出 |
| 配置中心 | Apollo | | @ConfigService.getAppConfig() |
| 定时任务 | XXL-Job | 2.2.0 | |
| HTTP 客户端 | OkHttp3 | 3.14.9 | |
| HTTP 客户端 | Feign | Spring Cloud OpenFeign | 微服务间调用 |
| 日志 | SLF4J + Logback | | @Slf4j + logstash-logback-encoder |
| 工具库 | Hutool / Guava | | 大量使用 |
| 简化代码 | Lombok | | @Data, @Builder, @Slf4j 等 |
| 构建 | Maven | | flatten-maven-plugin, JaCoCo |

### 前端 (ipm-ui)

| 类别 | 技术 | 版本 |
|------|------|------|
| 框架 | Vue 2 | ~2.7.13 |
| UI 库 | Element UI | 2.15.14 |
| 路由 | Vue Router | ^3.6.4 |
| 状态管理 | Vuex | ^3.6.2 |
| 构建工具 | Rsbuild | ^2.0.7 |
| CSS | Sass + UnoCSS | |
| HTTP | Axios | ^0.27.2 |
| 国际化 | Vue-i18n | ^8.27.2 |
| 微前端 | wujie-vue2 | ^1.0.3 |
| 工具 | @vueuse/core | ^8.9.4 |
| 包管理 | pnpm | 10.15.0 |

---

## 2. 项目结构

### 仓库概览

`
E:\WorkTree\ipm\
├── ipm-backend/          # 后端业务服务（transsion-ipm）
├── mp-project-service/   # 后端平台共享服务（mp-project-service）
├── ipm-ui/               # 前端 Vue 2 应用
└── CONTEXT.md            # 本文件
`

### ipm-backend 模块结构

`
ipm-backend/
├── ipm-config/                  # 配置服务
│   ├── ipm-config-api/          # DTO/VO/接口定义
│   ├── ipm-config-client/       # Feign 客户端
│   └── ipm-config-provider/     # 实现层
├── ipm-project/                 # 项目主业务模块（最大模块）
│   ├── ipm-project-api/         # DTO/VO/QO/注解/常量/远程接口
│   ├── ipm-project-client/      # Feign 客户端实现
│   └── ipm-project-provider/    # Controller/Service/Mapper/Entity
├── ipm-job/                     # 定时任务 (XXL-Job)
│   └── ipm-job-executor/
├── ipm-notify/                  # 通知服务
├── ipm-statistics/              # 统计服务
├── ipm-search/                  # 搜索服务
└── ipm-tones-project/           # Tones 项目模块
    ├── ipm-tones-project-api/
    ├── ipm-tones-project-client/
    └── ipm-tones-project-provider/
`

### mp-project-service 模块结构

`
mp-project-service/
├── mp-common/             # 公共工具（annotation/auth/config/constant/model/util/vo）
├── mp-web/                # Web 层
├── mp-project/            # 项目基础服务
│   ├── mp-project-api/
│   ├── mp-project-client/
│   └── mp-project-provider/
├── mp-auth/               # 权限服务
├── mp-document/           # 文档服务
├── mp-draft/              # 草稿服务
├── mp-task/               # 任务服务
├── mp-object/             # 对象服务
├── mp-group/              # 分组/人员服务
├── mp-kanban/             # 看板服务
├── mp-workflow/           # 工作流服务
├── mp-layout/             # 布局服务
├── mp-calendar/           # 日历服务
├── mp-multi-language/     # 多语言服务
├── mp-collection/         # 收藏服务
├── mp-storage-domain/     # 存储域服务
├── mp-operation-recent/   # 最近操作
├── mp-coding-rules/       # 编码规则
├── mp-object-model/       # 对象模型
├── mp-model-instantiation/ # 模型实例化
├── mp-material/           # 物料服务
├── mp-sap-material/       # SAP 物料集成
├── mp-sap-supplier/       # SAP 供应商集成
├── mp-domain-plan/        # 域计划
├── mp-image-information/  # 影像信息
├── mp-simple-document/    # 简单文档
├── mp-project-config/     # 项目配置
└── mp-app/                # 应用配置
`

### 子模块三层分离模式

每个业务模块严格遵循三层子模块：

| 子模块 | 职责 | 典型内容 |
|--------|------|----------|
| xxx-api | 契约层 | DTO/VO/QO/BO/AO、远程服务接口（@FeignClient 的接口）、注解、常量、枚举 |
| xxx-client | 客户端层 | Feign 客户端实现（extends api 接口）、Fallback 工厂 |
| xxx-provider | 实现层 | Controller、Service/ServiceImpl、Mapper + XML、Entity/PO、配置类、AOP |

### ipm-project-provider 包结构（按业务域组织）

`
com.transsion.ipm/
├── aisearch/           # AI 搜索
├── auth/               # 认证与权限
├── baselinenewmaterial/ # 基线新物料
├── bom/                # BOM 管理（物料清单）
├── cockpit/            # 驾驶舱
├── common/             # 公共常量
├── config/             # 配置（AOP切面、事件、流程）
├── controller/         # 顶层 Controller（老代码）
├── converter/          # 数据转换
├── domain/ref/         # 域引用（TBMs/TMMs/SAP集成）
├── feign/              # Feign 客户端
├── feishu/             # 飞书集成
├── generalexcel/       # 通用 Excel 导入导出
├── hardware/           # 硬件管理
├── hardwareboard/      # 硬件看板
├── image/              # 影像
├── img/                # 影像配置
├── jirasync/           # JIRA 同步
├── maindata/           # 主数据
├── manager/            # 管理器
├── masterplan/         # 主计划
├── milepost/           # 里程碑
├── mq/                 # 消息队列
├── objectconfig/       # 对象配置（@ObjectConfig注解）
├── productvalue/       # 产品价值
├── project/            # 项目（文档、实体、MapStruct）
├── prototyperequirement/ # 原型需求
├── qr/                 # QR 问题管理
├── recyclebin/         # 回收站
├── requirechange/      # 需求变更
├── sap/                # SAP 集成
├── service/            # 顶层 Service（老代码）
├── technologyproject/  # 技术项目
├── tr/                 # TR 评审任务
├── tranAI/             # 翻译 AI
├── util/               # 工具类
├── valve/              # 阀门（Pipeline模式）
└── weekmeeting/        # 周会管理
`

每个业务域包内部结构：
`
domain/
├── controller/         # REST 接口
├── service/            # Service 接口
│   └── impl/           # Service 实现
├── mapper/             # MyBatis Mapper 接口
│   └── xml/            # MyBatis XML
├── entity/ 或 po/      # 持久化对象
├── dto/                # 数据传输对象
├── vo/                 # 视图对象
├── qo/                 # 查询对象
├── constant/           # 域内常量
└── enums/              # 域内枚举
`

---

## 3. 编码规范

### 3.1 命名约定

| 类型 | 约定 | 示例 |
|------|------|------|
| Service 接口 | 无 I 前缀，无特殊后缀 | ProjectService, ElementService |
| Service 实现 | Impl 后缀 | ProjectServiceImpl, AuthModelinsServiceImpl |
| Controller | Controller 后缀 | ProjectController, TrTaskController |
| Mapper 接口 | Mapper 后缀 | ProjectMapper, AuthModelinsMapper |
| 持久化对象 | PO 后缀或实体名 | HardwareActivityAliasPO, Milepost, ProjectRefPlan |
| 视图对象 | VO 后缀 | AuthCheckVO, ProjectVO |
| 数据传输对象 | DTO 后缀 | ApprovalConclusionDTO, ProjectDTO |
| 查询对象 | QO 后缀 | AuditOpinionQO, ProjectQO |
| 业务对象 | BO 后缀 | AuthModelinsBO |
| 应用/动作对象 | AO 后缀 | TrElementAO, MappingTemplateAO |
| 常量类 | Constants 后缀（interface 或 class） | BomConstants（interface）, Constant（class） |
| 枚举 | Enum 后缀或业务名 | MilepostApproveStateEnum |
| Feign 客户端 | FeignService 后缀 | AgrRemoteFeignService, DicFeignService |
| Feign Fallback | Fallback / FallbackFactory 后缀 | AgrRemoteFeignServiceFallback |

**查询方法命名：**
- ind* / bulkFind — 按条件查找
- query* — 列表查询（分页场景）
- list* — 列表查询（非分页）
- get* — 获取单个

**新增方法命名：**
- add* / save* / create* — 不统一，三种都有

### 3.2 依赖注入

| 方式 | 使用量 | 占比 |
|------|--------|------|
| @Resource | 2388 | ~85% |
| @Autowired | 425 | ~15% |
| 构造器注入 | 极少 | <1% |

**事实规范：使用 @Resource 字段注入。**

### 3.3 注解使用

**Controller 层：**
`java
@RestController
@Api(value = "描述", tags = {"标签"})
@RequestMapping("ipm/module-name")  // 部分在方法级别写 path
public class XxxController {

    @Resource
    private XxxService xxxService;
    
    @ApiOperation("操作描述")
    @PostMapping(value = "ipm/xxx/action")
    public ResponseVO<T> action(@RequestBody XxxDTO dto) { ... }
}
`

**Service 层：**
`java
@Service
@Slf4j
public class XxxServiceImpl implements XxxService {

    @Resource
    private XxxMapper xxxMapper;
    
    @Transactional(rollbackFor = Exception.class)
    public void doSomething() { ... }
}
`

**Entity/PO 层：**
`java
@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
@TableName("table_name")
public class XxxPO implements Serializable {
    @TableId(value = "id", type = IdType.AUTO)
    private Integer id;

    private String bid;  // 业务ID
    
    // 审计字段
    private String createdBy;
    private Date createdTime;
    private String updatedBy;
    private Date updatedTime;
}
`

**或继承 BasePO：**
`java
@Data
@EqualsAndHashCode(callSuper = true)
@TableName(value = "table_name")
public class XxxPO extends BasePO {
    @TableId(value = "id", type = IdType.AUTO)
    private Integer id;
    private String bid;
}
`

**DTO/VO/QO 层：**
`java
@Data
public class XxxDTO {
    @ApiModelProperty("字段描述")
    private String fieldName;
}
`

**Mapper 层：**
`java
@Mapper
public interface XxxMapper {
    List<XxxPO> findXxxByBid(@Param("bid") String bid);
}
`

### 3.4 事务管理

- @Transactional(rollbackFor = Exception.class) 是唯一使用的事务注解形式
- 加在 **ServiceImpl** 的方法上，不加在接口上
- 统计：138 处使用（仅 ipm-project-provider）

### 3.5 异常处理

**全局异常处理器：**
- 位置：com.transsion.ipm.config.aspect.ExceptionAdvice
- 继承 BaseExceptionAdvice，使用 @RestControllerAdvice
- 处理：SsoException, MethodArgumentNotValidException, NullPointerException, TransactionException, SQLException, BussinessDataException

**业务异常：**
- 使用框架提供的 com.transsion.core.exception.BizException
- 1800 处引用 BizException
- 抛出方式：	hrow new BizException(code, message) 或 	hrow BizException.of(...)

**Feign 调用异常处理：**
`java
// 使用 CheckResponseUtils 解包 Feign 返回的 ResponseVO
List<XxxVO> result = CheckResponseUtils.getResult(feignService.findList(bids));
`

### 3.6 日志规范

- 框架：SLF4J + Logback，通过 @Slf4j 使用
- 统计：519 处 @Slf4j（仅 ipm-project-provider）
- 结构化日志：logstash-logback-encoder
- 使用模式：
  `java
  log.info("操作描述, param={}", param);
  log.error("---XxxHandler--- ERROR: {}", errorMsg);
  log.warn("警告描述: {}", detail);
  `

---

## 4. 公共组件清单

| 组件名 | 包路径 | 用途 | 使用示例 |
|--------|--------|------|----------|
| ResponseVO | com.transsion.core | 统一响应包装 | ResponseVO.returnSuccess(data), ResponseVO.create().code(code).message(msg) |
| RequestVO | com.transsion.core | 统一请求包装 | RequestVO<XxxDTO> |
| PagedResult | com.transsion.core | 分页结果 | PagedResult<Map<String, Object>> |
| PagedResultVO | com.transsion.mybatis.vo | 分页 VO | |
| BasePO | com.transsion.core | 基础 PO（审计字段） | extends BasePO |
| BizException | com.transsion.core.exception | 业务异常 | 	hrow new BizException(code, msg) |
| CheckResponseUtils | com.transsion.util.response | Feign 响应解包 | CheckResponseUtils.getResult(feignCall) |
| PropertyCopyUtils | com.transsion.util.bean | Bean 属性拷贝 | PropertyCopyUtils.copyProperties(src, Target.class) |
| CollectionUtils | com.transsion.util.collection | 集合工具 | CollectionUtils.isEmpty(list) |
| StringUtils | com.transsion.util.string | 字符串工具 | StringUtils.isEmpty(str), StringUtils.getRandomCode() |
| BatchExecutor | com.transsion.util.batch | 批量操作 | BatchExecutor.execute(items, batchSize, consumer) |
| SnowflakeIdWorker | com.transsion.util.unique | 雪花 ID 生成 | SnowflakeIdWorker.nextId() |
| SsoHelper | com.transsion.sso | SSO 用户信息 | SsoHelper.getJobNumber() (769 处引用) |
| CacheService | com.transsion.cache.service | Redis 缓存 | cacheService.get/set (252 处引用) |
| DictionaryApplicationService | com.transsion.dictionary.service | 字典查询 | 字典值获取 |
| HttpClientUtil | com.transsion.util.http | HTTP 请求 | HttpClientUtil.get/post |
| ExceptionConstructor | com.transsion.web.exception | 异常构造 | |
| BaseExceptionAdvice | com.transsion.core.exception.advice | 异常处理基类 | extends BaseExceptionAdvice |
| AbstractSpringTest | com.transsion.configuration | 测试基类 | extends AbstractSpringTest |
| PipelineDefinition | com.transsion.pattern.pipeline | Pipeline 模式 | 业务流程编排 |
| ObjectConfig 注解 | com.transsion.ipm.objectconfig | 对象级配置 | @ObjectConfig(type = "project", methods = {...}) |
| AuthDataPermission | com.transsion.ipm.annotation | 数据权限拦截 | @AuthDataPermission(refObjType = Constant.OBJ_TYPE_DOC) |
| OperationRecent | com.transsion.ipm.annotation | 最近操作记录 | @OperationRecent(type = Constant.OBJ_TYPE_DOC) |
| RecentLook | com.transsion.ipm.annotation | 最近浏览记录 | @LastAccess(type = "kanban_last_access") |
| BeanUtil (Hutool) | cn.hutool.core.bean | Bean 拷贝 | BeanUtil.copyProperties(src, Target.class) |
| JSON (Fastjson) | com.alibaba.fastjson | JSON 序列化 | JSON.toJSONString(obj), JSON.parseObject(str, Cls.class) |

---

## 5. 数据库规范

### 5.1 表命名

- 前缀：modelins_ 为模型实例化表（如 modelins_project, modelins_material）
- 无前缀的业务表也有（如 milepost, group_ref_employee, hardware_activity_alias）
- 命名策略：snake_case

### 5.2 字段命名

- 列名：snake_case
- Java 属性：camelCase
- MyBatis-Plus 配置：map-underscore-to-camel-case: true

### 5.3 主键策略

| 策略 | 使用方式 | 场景 |
|------|----------|------|
| 自增 | @TableId(type = IdType.AUTO) | 常规业务表 |
| 业务 ID | id 字段 + SnowflakeIdWorker 或 StringUtils.getRandomCode() | 需要跨系统引用的实体 |
| @TableId("bid") | bid 作为逻辑主键 | 部分实体以 bid 为 TableId |

### 5.4 审计字段

继承 BasePO 或手动定义：
- created_by (VARCHAR) — 创建人工号
- created_time (TIMESTAMP) — 创建时间
- updated_by (VARCHAR) — 更新人工号
- updated_time (TIMESTAMP) — 更新时间
- company_id (INTEGER) — 公司 ID（多租户）

### 5.5 软删除

- 字段：is_delete (BIT/TINYINT)
- 过滤：SQL 中显式写 WHERE is_delete = 0
- 872 处引用 is_delete
- **非自动过滤**，需在 XML 中手动添加条件

### 5.6 版本控制字段

部分表支持数据版本：
- data_bid — 数据业务 ID（与版本有关）
- data_revision — 数据修订版本（小版本）
- data_version — 数据版本（大版本）
- his_flag — 是否历史版本
- project_version — 项目版本

### 5.7 查询方式

- **主要方式**：MyBatis XML Mapper（mapper/xml/*.xml）
- Mapper XML 位置：与 Mapper 接口同包的 xml/ 子目录
- 配置：mapper-locations: classpath*:mapper/**/*Mapper.xml
- 复杂查询使用原生 SQL，简单查询可用 MyBatis-Plus Wrapper

---

## 6. 参考示例

### 标杆 Controller
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/productvalue/controller/ProductValueBoardController.java
- **原因**：结构清晰，RESTful 风格一致，@Resource 注入，ResponseVO.returnSuccess() 统一返回，@ApiOperation 注解完整。

### 标杆 Controller（复杂场景）
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/tr/controller/TrTaskController.java
- **原因**：展示了 RequestVO<T> 分页查询、MultipartFile 文件上传、多种返回类型的完整接口模式。

### 标杆 Service
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/service/impl/ProjectServiceImpl.java
- **原因**：最完整的 Service 实现，展示了 @ObjectConfig 注解、@Slf4j 日志、@Transactional 事务、Feign 调用、CheckResponseUtils 解包、Pipeline 模式等所有核心模式。

### 标杆 Entity
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/hardwareboard/entity/po/HardwareActivityAliasPO.java
- **原因**：继承 BasePO，@TableName + @TableId 配置，@ApiModelProperty 字段描述，标准的 PO 写法。

### 标杆 Mapper
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/mapper/ProjectMapper.java
- **原因**：接口简洁，@Mapper 注解，@Param 命名参数，方法命名清晰。

### 标杆 Mapper XML
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/mapper/xml/ProjectMapper.xml
- **原因**：展示了 
esultMap、sql 片段、oreach、if 条件、include、批量查询等完整 MyBatis XML 用法。

### 标杆 MapStruct Converter
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/project/mapstruct/QmsProjectMemberConverter.java
- **原因**：标准 MapStruct 写法，@Mapper + INSTANCE = Mappers.getMapper()，接口式转换定义。

### 标杆异常处理
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/main/java/com/transsion/ipm/config/aspect/ExceptionAdvice.java
- **原因**：全局异常处理器，展示了所有异常类型的统一处理模式。

### 标杆测试
- **文件**：ipm-backend/ipm-project/ipm-project-provider/src/test/java/com/transsion/ipm/bom/BomMaterialServiceTest.java
- **原因**：继承 AbstractSpringTest，@Resource 注入被测服务，JUnit 5，展示了集成测试的标准写法。

### 标杆常量
- **文件**：ipm-backend/ipm-project/ipm-project-api/src/main/java/com/transsion/ipm/common/Constant.java
- **原因**：class + public static final 的常量组织方式，按业务域分组，注释清晰。

---

## 7. AI 编码约束

基于以上分析，AI 在编写代码时应严格遵守：

### 必须遵守

1. **Java 版本**：使用 Java 8 语法，不使用 Java 11+ 特性（如 ar、
ecord、text blocks）。
2. **依赖注入**：使用 @Resource 字段注入，不用构造器注入。
3. **返回值包装**：Controller 统一返回 ResponseVO<T>，成功用 ResponseVO.returnSuccess(data)，失败用 ResponseVO.create().code().message()。
4. **异常处理**：业务异常用 BizException，不自定义新的异常基类。Feign 调用结果用 CheckResponseUtils.getResult() 解包。
5. **事务注解**：@Transactional(rollbackFor = Exception.class) 加在 ServiceImpl 方法上，不加在接口上。
6. **命名后缀**：PO 用 PO 后缀，VO 用 VO 后缀，DTO 用 DTO 后缀，QO 用 QO 后缀。
7. **Lombok**：Entity 用 @Data @Builder @AllArgsConstructor @NoArgsConstructor，DTO/VO 用 @Data，Service/Controller 用 @Slf4j。
8. **MyBatis XML**：SQL 写在 XML 文件中，XML 放在 mapper/xml/ 子目录，is_delete = 0 条件必须手动写。
9. **Swagger 注解**：Controller 方法加 @ApiOperation，DTO/VO 字段加 @ApiModelProperty，Controller 类加 @Api。
10. **用户信息获取**：通过 SsoHelper.getJobNumber() 获取当前用户工号。
11. **JSON 处理**：优先使用 Fastjson（JSON.toJSONString() / JSON.parseObject()）。
12. **Bean 拷贝**：优先使用 PropertyCopyUtils.copyProperties() 或 BeanUtil.copyProperties()。
13. **模块边界**：api 模块只放接口定义和数据对象，不放实现逻辑；provider 模块放实现。

### 建议遵守

14. **日志**：使用 @Slf4j + log.info/error/warn，关键操作打 info，异常打 error。
15. **常量**：域内常量用 interface 嵌套分组（如 BomConstants.Dictionary），全局常量用 class。
16. **Feign 客户端**：name 用配置化 ${service-name.feign.name}，url 用 ${service-name.feign.url}，加 FallbackFactory。
17. **分页查询**：入参用 RequestVO<T> 包装，返回用 PagedResult<T> 或 PagedResultVO<T>。
18. **MapStruct**：新模块推荐使用 MapStruct 做对象转换，INSTANCE = Mappers.getMapper(XxxConverter.class)。
19. **URL 路径**：Controller 路径统一以 ipm/ 为前缀。
20. **不引入新框架**：不引入项目中不存在的第三方库，优先使用 plm-framework 提供的能力。

### 禁止事项

21. **禁止删除已有逻辑**。
22. **禁止跨模块修改**
24. **禁止无关重构**。
