# SOC Lab: ELK, Sysmon and Snort

**Course project · March 2026** · Seneca Polytechnic

I built a small security operations environment: endpoint logs from Sysmon and network alerts from Snort flowed into the ELK stack (Elasticsearch, Logstash, Kibana), where I could search them and build dashboards.

## What I built
- **Collection.** Sysmon on Windows endpoints, Snort on the network with custom rules (SSH and FTP brute force, DDoS, XSS, SQL injection, oversized ICMP pings and SMB exploit traffic), rsyslog forwarding, and Filebeat and Winlogbeat shipping logs into Logstash and Elasticsearch.
- **Attacks and mapping.** I ran simulated attacks from Kali Linux, mapped each one to a MITRE ATT&CK technique, and checked how it showed up in the logs and where the monitoring had gaps.
- **Detection.** I built anomaly-detection pipelines with Painless scripting and Kibana dashboards over a public login dataset.

---

<sub>Educational lab in an isolated, virtualised environment.</sub>
