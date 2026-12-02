// InvalidImageNameFormatException.java - this file is part of skills-testing-system
// Copyright (C) 2026  Kirill Rudkovskii
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

package org.air_river.skills_testing_system.lib.exceptions;
import org.air_river.skills_testing_system.models.Student;

public class InvalidImageNameFormatException extends Exception {
    public InvalidImageNameFormatException(String imageName, Student student) {
        super("Error: invalid image name format '" + imageName + "'. Student id is " + student.getId());
        System.err.println(super.getMessage());
    }
}
