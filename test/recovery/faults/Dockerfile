# A version of core that is broken on purpose, for canary_drill.sh. FAULT: see core.rb.
ARG GOOD=jwallet/core:dev
FROM ${GOOD}
ARG FAULT
ENV FAULT=${FAULT}
COPY core.rb /app/core/fault.rb
RUN sed -i 's#^require "jwallet/telemetry/database"#&\nrequire_relative "../fault"#' bin/core && grep -q fault bin/core
