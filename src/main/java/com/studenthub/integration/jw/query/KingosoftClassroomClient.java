package com.studenthub.integration.jw.query;

import org.jsoup.Jsoup;
import org.jsoup.nodes.Element;
import org.springframework.stereotype.Component;
import java.util.*;
import java.util.regex.Pattern;

@Component
public class KingosoftClassroomClient {
    private final JwQueryTransport transport;
    public KingosoftClassroomClient(JwQueryTransport transport) { this.transport=transport; }
    public List<JwOption> semesters(String cookie) {
        return transport.options(cookie,"Ms_KBBP_FBXQLLJXAP","").stream()
                .map(o -> new JwOption(o.code().replace(",",""),o.name())).toList();
    }
    public List<JwOption> campuses(String cookie) { return transport.options(cookie,"MsSchoolArea",""); }
    public List<JwOption> buildings(String cookie,String campus) { return transport.options(cookie,"MsBuildingHouseXQ",campus); }
    public List<JwOption> types(String cookie) { return transport.options(cookie,"MsCodeset","DM-JSLX"); }

    public List<Room> empty(String cookie,String semester,String campus,String building,String type,
                            int week,int weekday,List<Integer> sections) {
        String sectionCsv=sections.stream().map(String::valueOf).collect(java.util.stream.Collectors.joining(","));
        var form=new LinkedHashMap<String,String>();
        form.put("xnxq",semester.substring(0,4)+","+semester.substring(4));
        form.put("hidJS",""); form.put("hidDJ",sectionCsv); form.put("hidMIN","1"); form.put("hidMAX","100");
        form.put("xn",semester.substring(0,4)); form.put("xn1",""); form.put("_xq",""); form.put("xq_m",semester.substring(4));
        form.put("selXQ",campus); form.put("txtZC",String.valueOf(week)); form.put("seldsz","");
        form.put("selZ",String.valueOf(weekday)); form.put("selZ2",String.valueOf(weekday));
        form.put("selDJ",sections.stream().map(n->"第"+n+"节").collect(java.util.stream.Collectors.joining(",")));
        form.put("hidselZ","1"); form.put("txtXJXL","1-2"); form.put("selJSLX",type); form.put("sel_lf",building);
        form.put("menucode_current","SB11");
        return parse(transport.post(cookie,"/kbbp/dykb.fzcjcckkxjsi_data.jsp",form,JwQueryTransport.GBK));
    }

    /** 学校打印报表：每组有校区、类型、计数，多页表格必须全部读完。 */
    public List<Room> parse(String html) {
        var doc=Jsoup.parse(html);
        if(!doc.text().contains("空闲教室一览表")) throw JwQueryTransport.upstream();
        if(doc.text().contains("没有检索到记录")) return List.of();
        var result=new ArrayList<Room>(); var identities=new HashSet<String>(); int declared=0;
        var groups=doc.select("div[group=group]");
        if(groups.isEmpty()) throw JwQueryTransport.upstream();
        for(Element group:groups) {
            String text=group.text();
            var m=Pattern.compile("校区[：:]\\s*(.*?)\\s*教室类型[：:]\\s*(.*?)\\s*空闲教室数[：:]\\s*(\\d+)").matcher(text);
            if(!m.find()) throw JwQueryTransport.upstream();
            String campus=m.group(1).trim(),type=m.group(2).trim(); int expected=Integer.parseInt(m.group(3)); declared+=expected;
            Element table=group.nextElementSibling();
            if(table==null||!table.tagName().equals("table")) throw JwQueryTransport.upstream();
            int parsed=0;
            for(Element row:table.select("tbody > tr")) {
                var cells=row.children().stream().filter(e->e.tagName().equals("td")).toList();
                if(cells.size()%2!=0) throw JwQueryTransport.upstream();
                for(int i=0;i<cells.size();i+=2) {
                    String name=cells.get(i).text().trim();String capacity=cells.get(i+1).text().trim();
                    if(name.isBlank()&&capacity.isBlank()) continue;
                    if(name.isBlank()||!capacity.matches("\\d{1,6}")) throw JwQueryTransport.upstream();
                    parsed++;
                    // 重复打印行不得变成重复教室；保留不同校区/名称/类型的记录。
                    String identity=campus+"|"+type+"|"+name;
                    if(identities.add(identity)) result.add(new Room(name,campus,type,Integer.parseInt(capacity),physical(name,type)));
                }
            }
            if(parsed!=expected) throw JwQueryTransport.upstream();
        }
        if(declared==0) return List.of();
        return List.copyOf(result);
    }
    private static boolean physical(String name,String type) {
        if(type.equals("场地")) return false;
        return !Pattern.compile("平台|校外实践|线上|网络课程|虚拟").matcher(name).find();
    }
    public record Room(String roomName,String campusName,String type,int capacity,boolean physicalRoom) { }
}
