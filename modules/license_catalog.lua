-- GitHub/choosealicense.com templates, snapshot 123b52f40b410e9b0f9b15763373ef263a9c7284.
-- Titles are matched in the heading, not in references to other licenses later
-- in the document. Specific variants precede their broader families.
function headings()
    return {
        { "0BSD", { "bsd zero clause license" } },
        { "AFL-3.0", { "academic free license", "3.0" } },
        { "AGPL-3.0", { "gnu affero general public license", "version 3" } },
        { "Apache-2.0", { "apache license", "version 2.0" } },
        { "Artistic-2.0", { "artistic license 2.0" } },
        { "BlueOak-1.0.0", { "blue oak model license", "1.0.0" } },
        { "BSD-2-Clause", { "bsd 2-clause license" } },
        { "BSD-3-Clause-Clear", { "clear bsd license" } },
        { "BSD-3-Clause", { "bsd 3-clause license" } },
        { "BSD-4-Clause", { "bsd 4-clause license" } },
        { "BSL-1.0", { "boost software license", "version 1.0" } },
        { "CC-BY-4.0", { "attribution 4.0 international" } },
        { "CC-BY-SA-4.0", { "attribution-sharealike 4.0 international" } },
        { "CC0-1.0", { "cc0 1.0 universal" } },
        { "CECILL-2.1", { "contrat de licence de logiciel libre cecill", "version 2.1" } },
        { "CERN-OHL-P-2.0", { "cern open hardware licence version 2 - permissive" } },
        { "CERN-OHL-S-2.0", { "cern open hardware licence version 2 - strongly reciprocal" } },
        { "CERN-OHL-W-2.0", { "cern open hardware licence version 2 - weakly reciprocal" } },
        { "ECL-2.0", { "educational community license", "version 2.0" } },
        { "EPL-1.0", { "eclipse public license", "v 1.0" } },
        { "EPL-2.0", { "eclipse public license", "v 2.0" } },
        { "EPL-2.0", { "eclipse public license", "version 2.0" } },
        { "EUPL-1.1", { "european union public licence", "v. 1.1" } },
        { "EUPL-1.2", { "european union public licence", "v. 1.2" } },
        { "GFDL-1.3", { "gnu free documentation license", "version 1.3" } },
        { "GPL-2.0", { "gnu general public license", "version 2" } },
        { "GPL-3.0", { "gnu general public license", "version 3" } },
        { "ISC", { "isc license" } },
        { "LGPL-2.1", { "gnu lesser general public license", "version 2.1" } },
        { "LGPL-3.0", { "gnu lesser general public license", "version 3" } },
        { "LPPL-1.3c", { "latex project public license", "1.3c" } },
        { "MIT-0", { "mit no attribution" } },
        { "MIT", { "mit license" } },
        { "MPL-2.0", { "mozilla public license", "2.0" } },
        { "MS-PL", { "microsoft public license" } },
        { "MS-RL", { "microsoft reciprocal license" } },
        { "MulanPSL-2.0", { "木兰宽松许可证", "第2版" } },
        { "MulanPSL-2.0", { "mulan permissive software license", "version 2" } },
        { "NCSA", { "university of illinois/ncsa open source license" } },
        { "ODbL-1.0", { "odc open database license", "(odbl)" } },
        { "OFL-1.1", { "sil open font license", "version 1.1" } },
        { "OSL-3.0", { "open software license", "3.0" } },
        { "PostgreSQL", { "postgresql license" } },
        { "Unlicense", { "free and unencumbered software released into the public domain" } },
        { "UPL-1.0", { "universal permissive license", "version 1.0" } },
        { "Vim", { "vim license" } },
        { "WTFPL", { "do what the fuck you want to public license", "version 2" } },
        { "Zlib", { "zlib license" } },
    }
end

function bodies()
    return {
        {
            "BSD-2-Clause-Patent",
            { "redistribution and use in source and binary forms", "irrevocable", "patent license" },
        },
        { "MIT", { "permission is hereby granted, free of charge", "deal in the software without restriction" } },
        { "ISC", { "permission to use, copy, modify, and/or distribute this software" } },
        { "Zlib", { "this software is provided", "the origin of this software must not be misrepresented" } },
    }
end
