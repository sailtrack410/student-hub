package com.studenthub.integration.jw.query;

import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Element;
import org.springframework.stereotype.Component;
import java.util.*;

@Component
public class KingosoftExamClient {
    private final JwQueryTransport transport;
    public KingosoftExamClient(JwQueryTransport transport) { this.transport = transport; }

    public List<JwOption> semesters(String cookie) {
        return transport.options(cookie, "Ms_COMMON_FBXNXQ", "xtdm=jw&zxtdm=7&kgmc=kw_fbksap");
    }
    public List<JwOption> rounds(String cookie, String semester) {
        return transport.options(cookie, "Ms_KSSW_FBKSLC", "xtdm=jw&zxtdm=7&kgmc=kw_fbksap&xnxq=" + semester);
    }
    public List<Exam> exams(String cookie, JwOption semester, JwOption round) {
        String code = semester.code();
        var form = new LinkedHashMap<String,String>();
        form.put("xn", code.substring(0,4)); form.put("xq", code.substring(4));
        form.put("title", round.name()); form.put("xnxq", code); form.put("kslc", round.code());
        form.put("menucode_current", "S20403");
        return parse(transport.post(cookie, "/student/ksap.ksapb_date.jsp", form, JwQueryTransport.GBK));
    }

    /** 非空样本尚无学校实测：按列名解析；未知结构报错，不猜固定列序。 */
    public List<Exam> parse(String html) {
        var doc = Jsoup.parse(html);
        if (!doc.text().contains("考试安排表")) throw JwQueryTransport.upstream();
        if (doc.text().contains("没有检索到记录") || doc.text().contains("暂无考试课程记录")) return List.of();
        var result = new ArrayList<Exam>();
        for (Element table : doc.select("table")) {
            Map<String,Integer> headers = null;
            for (Element tr : table.select("tr")) {
                // 排除嵌套表格导致的重复/串列。
                if (tr.closest("table") != table) continue;
                var cells = tr.children().stream().filter(e -> e.tagName().matches("td|th")).toList();
                if (cells.isEmpty()) continue;
                var candidate = new HashMap<String,Integer>();
                for (int i=0;i<cells.size();i++) candidate.put(normalize(cells.get(i).text()), i);
                if (index(candidate,"课程名称","考试课程","课程") != null) { headers=candidate; continue; }
                if (headers == null) continue;
                String name = field(cells,headers,"课程名称","考试课程","课程");
                if (name == null || name.isBlank() || name.contains("合计") || name.startsWith("第 ")) continue;
                String courseCode=field(cells,headers,"课程编号","课程代码","课程编码");
                var codeMatcher=java.util.regex.Pattern.compile("^\\[([^]]+)]\\s*(.+)$").matcher(name);
                if (codeMatcher.matches()) { if(courseCode==null) courseCode=codeMatcher.group(1); name=codeMatcher.group(2); }
                result.add(new Exam(courseCode,name,field(cells,headers,"考试日期","日期"),
                        field(cells,headers,"考试时间","时间"),field(cells,headers,"考试地点","考场","教室"),
                        field(cells,headers,"座位号","座位"),field(cells,headers,"考核方式","考试方式","考试类型")));
            }
        }
        if (result.isEmpty()) throw JwQueryTransport.upstream();
        return List.copyOf(result);
    }
    private static String normalize(String s) { return s.replaceAll("[\\s\\u00a0\\u3000]+", ""); }
    private static Integer index(Map<String,Integer> h,String... names) {
        for(String n:names) if(h.containsKey(n)) return h.get(n); return null;
    }
    private static String field(List<Element> cells,Map<String,Integer> h,String... names) {
        Integer i=index(h,names); if(i==null) return null;
        if(i>=cells.size()) throw JwQueryTransport.upstream();
        String s=cells.get(i).text().trim(); return s.isEmpty()?null:s;
    }
    public record Exam(String courseCode,String courseName,String examDate,String examTime,
                       String location,String seatNo,String examType) { }
}
