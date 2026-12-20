\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{hcmut-report}[2026/12/20 gemm-accel: dựa trên report class, có \string\chapter]

\DeclareOption*{\PassOptionsToClass{\CurrentOption}{report}}
\ProcessOptions\relax
\LoadClass[12pt,a4paper]{report}

\RequirePackage[utf8]{vntex,inputenc}
\RequirePackage{anyfontsize,amsmath,amssymb}
\RequirePackage[T5]{fontenc}
\RequirePackage{lmodern}

\RequirePackage{geometry,graphicx,indentfirst,setspace}
\RequirePackage{booktabs}
\RequirePackage[center]{caption}

\RequirePackage{fancyhdr,titlesec,hyperref}

\RequirePackage[vietnamese]{babel}

% Custom commands
\newcommand{\Month}{%
  \ifcase \the\month
  \or Tháng 1%
  \or Tháng 2%
  \or Tháng 3%
  \or Tháng 4%
  \or Tháng 5%
  \or Tháng 6%
  \or Tháng 7%
  \or Tháng 8%
  \or Tháng 9%
  \or Tháng 10%
  \or Tháng 11%
  \or Tháng 12%
  \fi
}

\newcommand{\@upperuniname}{Đại học Quốc gia TP. Hồ Chí Minh}
\newcommand{\@uniname}{Trường Đại học Bách khoa}

\newcommand{\@deptname}{Khoa Khoa học và Kỹ thuật Máy tính}
\newcommand{\deptname}[1]{\renewcommand{\@deptname}{#1}}

\newcommand{\@coursename}{Đồ án Chuyên ngành}
\newcommand{\coursename}[1]{\renewcommand{\@coursename}{#1}}

\newcommand{\@reporttype}{Báo cáo Kỹ thuật}
\newcommand{\reporttype}[1]{\renewcommand{\@reporttype}{#1}}

\renewcommand{\@title}{Tiêu đề báo cáo}

\newcommand{\@advisor}{& Giảng viên hướng dẫn &}
\newcommand{\advisor}[1]{\renewcommand{\@advisor}{#1}}

\newcommand{\@stuname}{& Sinh viên thực hiện & MSSV \\}
\newcommand{\stuname}[1]{\renewcommand{\@stuname}{#1}}

\newcommand{\@reportplace}{TP. Hồ Chí Minh}
\newcommand{\reportplace}[1]{\renewcommand{\@reportplace}{#1}}

\newcommand{\@reporttime}{\Month\ năm \the\year}
\newcommand{\reporttime}[1]{\renewcommand{\@reporttime}{#1}}

\geometry{
  paper=a4paper,
  left=3cm,
  right=2cm,
  vmargin=2cm,
  includeheadfoot=true,
  headheight=40pt
}

\onehalfspacing
\raggedbottom
\renewcommand{\arraystretch}{1.2}

\setcounter{secnumdepth}{3}
\setcounter{tocdepth}{3}

\AtBeginDocument{\counterwithin{equation}{section}}
\AtBeginDocument{\counterwithin{table}{section}}
\AtBeginDocument{\counterwithin{figure}{section}}

\hypersetup{
  colorlinks=true,
  linkcolor=black,
  urlcolor=blue!70!black
}

\renewcommand{\headrulewidth}{0.3pt}
\renewcommand{\footrulewidth}{0pt}

\pagestyle{fancy}
\fancyhf{}

\if@twoside
  \fancyhead[EL]{
    \rmfamily\footnotesize\bfseries
    \begin{tabular}{@{}rl@{}}
      \raisebox{-4pt}{\includegraphics[width=20pt]{graphics/hcmut.png}} &
      \begin{tabular}{@{}l@{}}
        \@uniname \\
        \@deptname
      \end{tabular}
    \end{tabular}
  }
  \fancyhead[OR]{
    \rmfamily\footnotesize\bfseries
    \begin{tabular}{@{}rl@{}}
      \begin{tabular}{@{}r@{}}
        \@uniname \\
        \@deptname
      \end{tabular} &
      \raisebox{-4pt}{\includegraphics[width=20pt]{graphics/hcmut.png}}
    \end{tabular}
  }
\else
  \fancyhead[R]{
    \rmfamily\footnotesize\bfseries
    \begin{tabular}{@{}rl@{}}
      \begin{tabular}{@{}r@{}}
        \@uniname \\
        \@deptname
      \end{tabular} &
      \raisebox{-4pt}{\includegraphics[width=20pt]{graphics/hcmut.png}}
    \end{tabular}
  }
\fi

\fancyfoot[C]{\thepage}

% Trang mở chương: bỏ header, giữ số trang ở chân
\fancypagestyle{plain}{\fancyhf{}\fancyfoot[C]{\thepage}\renewcommand{\headrulewidth}{0pt}}

% Tiêu đề chương: "Chương N" một dòng, tên chương dòng dưới, chữ thường (REPORT_STRUCTURE_GUIDE §6)
\titleformat{\chapter}[display]
  {\normalfont\bfseries\centering}
  {\Large\chaptertitlename\ \thechapter}{8pt}{\LARGE}
\titlespacing*{\chapter}{0pt}{0pt}{24pt}
\titleformat{\section}{\normalfont\large\bfseries}{\thesection}{0.8em}{}
\titleformat{\subsection}{\normalfont\normalsize\bfseries}{\thesubsection}{0.8em}{}
\titleformat{\subsubsection}{\normalfont\normalsize\bfseries\itshape}{\thesubsubsection}{0.8em}{}

\newcommand{\coverpage}{
  \pagestyle{empty}
  \begin{titlepage}
    \centering
    \vspace*{0.2cm}
    {\bfseries\MakeUppercase{\@upperuniname}\par}
    {\bfseries\MakeUppercase{\@uniname}\par}
    {\bfseries\MakeUppercase{\@deptname}\par}
    \vfill
    \includegraphics[scale=0.42]{graphics/hcmut.png}
    \vfill
    {\Large\bfseries \@coursename\par}
    \vspace{6pt}
    \rule{0.88\linewidth}{0.08em}\par
    % {\large\bfseries \@reporttype\par}
    \vspace{14pt}
    \begin{minipage}{0.88\linewidth}
      \centering\LARGE\bfseries\setstretch{1.25}\@title\par
    \end{minipage}\par
    \vspace{14pt}
    \rule{0.88\linewidth}{0.08em}\par
    \vfill
    \mdseries
    \begin{tabular}{@{}rll@{}}
      GVHD: \@advisor \\
      SVTH: \@stuname \\
    \end{tabular}
    \vfill
    {\bfseries\MakeUppercase{\@reportplace, \@reporttime}\par}
    \vspace*{0.2cm}
  \end{titlepage}
  \clearpage
  \pagestyle{fancy}
}
