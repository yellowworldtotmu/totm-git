FROM gitea/gitea:28.5.0
RUN apk add --no-cache postgresql17-client
COPY start.sh /usr/local/bin/start.sh
RUN chmod 755 /usr/local/bin/start.sh
ENTRYPOINT ["/usr/local/bin/start.sh"]
CMD ["/usr/bin/s6-svscan", "/etc/s6"]
